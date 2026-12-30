/// График эмпирической кривой усталости по сегментам трека.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../pace/endurance_model.dart';

class RaceLiveFatigueChart extends StatelessWidget {
  const RaceLiveFatigueChart({super.key, required this.points});

  final List<FatigueCurvePoint> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      key: const ValueKey('race-result-fatigue-chart'),
      height: 170,
      width: double.infinity,
      child: CustomPaint(
        painter: _FatiguePainter(
          points: points,
          lineColor: theme.colorScheme.primary,
          gridColor: Colors.white24,
          textColor: Colors.white70,
        ),
      ),
    );
  }
}

class _FatiguePainter extends CustomPainter {
  _FatiguePainter({
    required this.points,
    required this.lineColor,
    required this.gridColor,
    required this.textColor,
  });

  final List<FatigueCurvePoint> points;
  final Color lineColor;
  final Color gridColor;
  final Color textColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const left = 42.0;
    const right = 10.0;
    const top = 12.0;
    const bottom = 24.0;
    final chartWidth = math.max(1.0, size.width - left - right);
    final chartHeight = math.max(1.0, size.height - top - bottom);
    var minPct = 0.0;
    var maxPct = 0.0;
    var maxMeters = 0.0;
    for (final point in points) {
      minPct = math.min(minPct, point.changeFromStartPct);
      maxPct = math.max(maxPct, point.changeFromStartPct);
      maxMeters = math.max(maxMeters, point.endM);
    }
    if (maxMeters <= 0) maxMeters = 1;
    final span = math.max(1.0, maxPct - minPct);
    final minY = minPct - span * 0.12;
    final maxY = maxPct + span * 0.12;

    double xFor(double meters) => left + chartWidth * (meters / maxMeters);
    double yFor(double pct) =>
        top + chartHeight * (1 - (pct - minY) / (maxY - minY));

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final pct in [minPct, 0.0, maxPct]) {
      final y = yFor(pct);
      canvas.drawLine(
        Offset(left, y),
        Offset(size.width - right, y),
        gridPaint,
      );
      _label(canvas, '${pct.round()}%', Offset(0, y - 7), textColor, 10);
    }

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final x = xFor(point.endM);
      final y = yFor(point.changeFromStartPct);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(xFor(points.last.endM), yFor(0))
      ..lineTo(xFor(points.first.endM), yFor(0))
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..color = lineColor.withValues(alpha: 0.16)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    final dotPaint = Paint()..color = lineColor;
    for (final point in points) {
      canvas.drawCircle(
        Offset(xFor(point.endM), yFor(point.changeFromStartPct)),
        2.6,
        dotPaint,
      );
    }
    _label(
      canvas,
      '${(points.first.startM / 1000).toStringAsFixed(0)} км',
      Offset(left, size.height - 18),
      textColor,
      10,
    );
    _label(
      canvas,
      '${(points.last.endM / 1000).toStringAsFixed(0)} км',
      Offset(size.width - right - 42, size.height - 18),
      textColor,
      10,
    );
  }

  void _label(
    Canvas canvas,
    String text,
    Offset offset,
    Color color,
    double fontSize,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _FatiguePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.textColor != textColor;
  }
}
