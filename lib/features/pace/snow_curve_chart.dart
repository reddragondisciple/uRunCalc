/// Карточка снежной кривой в результатах калибровки.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import 'calibration.dart';
import 'environment_factors.dart';
import 'factor_profile.dart';

enum SnowCurveAxis { temperature, depth }

class SnowCurveCard extends StatefulWidget {
  const SnowCurveCard({
    super.key,
    required this.data,
    required this.profile,
    required this.checked,
    required this.onChanged,
  });

  final CalibrationSnowCurve data;
  final FactorProfile profile;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  State<SnowCurveCard> createState() => _SnowCurveCardState();
}

class _SnowCurveCardState extends State<SnowCurveCard> {
  SnowCurveAxis _axis = SnowCurveAxis.temperature;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final profile = widget.profile;
    final depthCm = _formatNumber(data.referenceDepthM * 100, 1);
    final tempText = _formatTemp(data.referenceTempC);
    final quality = switch (data.quality) {
      CalibrationQuality.strong => AppStrings.calibrationQualityStrong,
      CalibrationQuality.rough => AppStrings.calibrationQualityRough,
      CalibrationQuality.insufficient =>
        AppStrings.calibrationQualityInsufficient,
    };
    return Card(
      key: const ValueKey('calibration-snow-curve'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              AppStrings.calibrationSnowCurveTitle,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
            const SizedBox(height: 4),
            const Text(
              AppStrings.calibrationSnowCurveDescription,
              style: TextStyle(fontSize: 11, color: Colors.grey, height: 1.3),
            ),
            const SizedBox(height: 8),
            if (!data.applicable) ...[
              Text(
                data.note ?? AppStrings.calibrationSnowCurveInsufficientTitle,
                key: const ValueKey('calibration-snow-curve-note'),
                style: const TextStyle(color: AppColors.warning, fontSize: 12),
              ),
              if (data.trackCount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  AppStrings.calibrationSnowCurveStats(
                    tracks: data.trackCount,
                    km: data.distanceKm.toStringAsFixed(1),
                    quality: quality,
                  ),
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ] else ...[
              Text(
                AppStrings.calibrationSnowCurveStats(
                  tracks: data.trackCount,
                  km: data.distanceKm.toStringAsFixed(1),
                  quality: quality,
                ),
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<SnowCurveAxis>(
                  key: const ValueKey('calibration-snow-curve-axis'),
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: SnowCurveAxis.temperature,
                      label: Text(AppStrings.calibrationSnowCurveTempAxis),
                    ),
                    ButtonSegment(
                      value: SnowCurveAxis.depth,
                      label: Text(AppStrings.calibrationSnowCurveDepthAxis),
                    ),
                  ],
                  selected: {_axis},
                  onSelectionChanged: (value) {
                    setState(() => _axis = value.first);
                  },
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _axis == SnowCurveAxis.temperature
                    ? AppStrings.calibrationSnowCurveAtDepth(depthCm)
                    : AppStrings.calibrationSnowCurveAtTemp(tempText),
                key: const ValueKey('calibration-snow-curve-reference'),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 170,
                child: CustomPaint(
                  key: const ValueKey('calibration-snow-curve-chart'),
                  size: Size.infinite,
                  painter: _SnowCurvePainter(
                    data: data,
                    profile: profile,
                    axis: _axis,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  _legendLine(Colors.grey, dashed: true),
                  const SizedBox(width: 4),
                  const Text(
                    AppStrings.calibrationSnowCurveOld,
                    style: TextStyle(fontSize: 10, color: Colors.grey),
                  ),
                  const SizedBox(width: 12),
                  _legendLine(AppColors.accent, dashed: false),
                  const SizedBox(width: 4),
                  const Text(
                    AppStrings.calibrationSnowCurveNew,
                    style: TextStyle(fontSize: 10, color: Colors.grey),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _axis == SnowCurveAxis.temperature
                    ? AppStrings.calibrationSnowCurveTempRange(
                        _formatTemp(data.minObservedTempC),
                        _formatTemp(data.maxObservedTempC),
                      )
                    : AppStrings.calibrationSnowCurveDepthRange(
                        _formatNumber(data.minObservedDepthM * 100, 1),
                        _formatNumber(data.maxObservedDepthM * 100, 1),
                      ),
                key: const ValueKey('calibration-snow-curve-range'),
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
              const SizedBox(height: 4),
              Text(
                _axis == SnowCurveAxis.depth
                    ? AppStrings.calibrationSnowCurveDepthHint(
                        _formatNumber(profile.snow.thresholdM * 100, 1),
                        _formatNumber(profile.snow.deepFromM * 100, 0),
                        profile.snow.deepCap.toStringAsFixed(2),
                      )
                    : AppStrings.calibrationSnowCurveTempHint,
                key: const ValueKey('calibration-snow-curve-hint'),
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
              CheckboxListTile(
                key: const ValueKey('calibration-snow-curve-apply'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: widget.checked,
                onChanged: widget.onChanged == null
                    ? null
                    : (value) => widget.onChanged!(value ?? false),
                title: const Text(
                  AppStrings.calibrationSnowCurveApply,
                  style: TextStyle(fontSize: 13),
                ),
              ),
              for (final knot in data.knots)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    AppStrings.calibrationSnowCurveKnotLine(
                      temp: _formatTemp(knot.tempC),
                      before: knot.before.toStringAsFixed(2),
                      after: knot.after.toStringAsFixed(2),
                      status: !knot.calibrated
                          ? (knot.changed
                                ? AppStrings.calibrationSnowCurveSmooth
                                : AppStrings.calibrationSnowCurveNoData)
                          : '${knot.distanceKm.toStringAsFixed(1)} км',
                    ),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _legendLine(Color color, {required bool dashed}) => SizedBox(
    width: 16,
    height: 6,
    child: CustomPaint(painter: _LegendLinePainter(color, dashed: dashed)),
  );

  static String _formatTemp(double value) {
    final rounded = value.abs() < 0.05 ? 0.0 : value;
    final text = rounded.abs() < 0.05 ? '0' : _formatNumber(rounded.abs(), 1);
    return rounded > 0 ? '+$text' : (rounded < 0 ? '-$text' : '0');
  }

  static String _formatNumber(double value, int decimals) {
    var text = value.toStringAsFixed(decimals);
    if (text.contains('.')) {
      while (text.endsWith('0')) {
        text = text.substring(0, text.length - 1);
      }
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text;
  }
}

class _LegendLinePainter extends CustomPainter {
  const _LegendLinePainter(this.color, {required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    const dash = 3.0;
    for (var x = 0.0; x < size.width; x += dash * 2) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dash, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LegendLinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dashed != dashed;
}

class _SnowCurvePainter extends CustomPainter {
  const _SnowCurvePainter({
    required this.data,
    required this.profile,
    required this.axis,
  });

  final CalibrationSnowCurve data;
  final FactorProfile profile;
  final SnowCurveAxis axis;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 34.0;
    const right = 8.0;
    const top = 8.0;
    const bottom = 20.0;
    final chart = Rect.fromLTRB(
      left,
      top,
      size.width - right,
      size.height - bottom,
    );
    if (chart.width <= 0 || chart.height <= 0) return;

    final knotXs = [for (final knot in data.knots) knot.tempC];
    final double xMin;
    final double xMax;
    if (axis == SnowCurveAxis.temperature) {
      xMin = (knotXs.isEmpty ? -18.0 : knotXs.reduce(math.min) - 3);
      xMax = (knotXs.isEmpty ? 4.0 : knotXs.reduce(math.max) + 2);
    } else {
      xMin = 0;
      final maxObserved = data.maxObservedDepthM;
      xMax = math.max(
        0.5,
        math.max(maxObserved * 1.2, profile.snow.deepFromM * 1.5),
      );
    }

    double valueAt(ProfileCurve curve, double x) {
      if (axis == SnowCurveAxis.temperature) {
        return snowCurveFactor(
          curve: curve,
          profile: profile,
          effectiveDepthM: data.referenceDepthM,
          tempC: x,
        );
      }
      return snowCurveFactor(
        curve: curve,
        profile: profile,
        effectiveDepthM: x,
        tempC: data.referenceTempC,
      );
    }

    final oldPoints = <Offset>[];
    final newPoints = <Offset>[];
    var yMin = double.infinity;
    var yMax = double.negativeInfinity;
    const samples = 70;
    for (var i = 0; i <= samples; i++) {
      final t = i / samples;
      final x = xMin + (xMax - xMin) * t;
      final oldY = valueAt(data.current, x);
      final newY = valueAt(data.proposed, x);
      oldPoints.add(Offset(x, oldY));
      newPoints.add(Offset(x, newY));
      yMin = math.min(yMin, math.min(oldY, newY));
      yMax = math.max(yMax, math.max(oldY, newY));
    }
    if (!yMin.isFinite || !yMax.isFinite) {
      yMin = 1.0;
      yMax = 1.2;
    }
    final pad = math.max(0.01, (yMax - yMin) * 0.12);
    yMin = math.max(0.5, yMin - pad);
    yMax = yMax + pad;

    double xOf(double value) =>
        chart.left + (value - xMin) / (xMax - xMin) * chart.width;
    double yOf(double value) =>
        chart.bottom - (value - yMin) / (yMax - yMin) * chart.height;

    // Диапазон данных.
    final bandMin = axis == SnowCurveAxis.temperature
        ? data.minObservedTempC
        : data.minObservedDepthM;
    final bandMax = axis == SnowCurveAxis.temperature
        ? data.maxObservedTempC
        : data.maxObservedDepthM;
    final bandLeft = xOf(bandMin.clamp(xMin, xMax).toDouble());
    final bandRight = xOf(bandMax.clamp(xMin, xMax).toDouble());
    if (bandRight > bandLeft) {
      canvas.drawRect(
        Rect.fromLTRB(bandLeft, chart.top, bandRight, chart.bottom),
        Paint()..color = Colors.lightBlue.withValues(alpha: 0.12),
      );
    }

    // Сетка и оси.
    final gridPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = chart.top + chart.height * i / 2;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
      final value = yMax - (yMax - yMin) * i / 2;
      _label(
        canvas,
        value.toStringAsFixed(2),
        Offset(0, y - 6),
        width: chart.left - 4,
        align: TextAlign.right,
      );
    }
    canvas.drawLine(
      Offset(chart.left, chart.bottom),
      Offset(chart.right, chart.bottom),
      gridPaint,
    );
    for (var i = 0; i <= 3; i++) {
      final t = i / 3;
      final x = chart.left + chart.width * t;
      final value = xMin + (xMax - xMin) * t;
      final text = axis == SnowCurveAxis.temperature
          ? '${value.round()}°'
          : '${(value * 100).round()}';
      _label(
        canvas,
        text,
        Offset(x - 18, chart.bottom + 4),
        width: 36,
        align: TextAlign.center,
      );
    }

    void drawCurve(List<Offset> points, Color color, double width) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final point = Offset(xOf(points[i].dx), yOf(points[i].dy));
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      final paint = Paint()
        ..color = color
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, paint);
    }

    void drawDashedCurve(List<Offset> points, Color color) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final point = Offset(xOf(points[i].dx), yOf(points[i].dy));
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke;
      for (final metric in path.computeMetrics()) {
        var distance = 0.0;
        while (distance < metric.length) {
          final next = math.min(distance + 5, metric.length);
          canvas.drawPath(metric.extractPath(distance, next), paint);
          distance += 9;
        }
      }
    }

    drawDashedCurve(oldPoints, Colors.grey);
    drawCurve(newPoints, AppColors.accent, 2.2);

    if (axis == SnowCurveAxis.temperature) {
      for (final knot in data.knots) {
        if (!knot.calibrated) continue;
        final value = valueAt(data.proposed, knot.tempC);
        final point = Offset(xOf(knot.tempC), yOf(value));
        canvas.drawCircle(point, 3, Paint()..color = AppColors.accent);
      }
    }
  }

  void _label(
    Canvas canvas,
    String text,
    Offset offset, {
    required double width,
    required TextAlign align,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 9, color: Colors.grey),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
    )..layout(minWidth: width, maxWidth: width);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _SnowCurvePainter oldDelegate) =>
      oldDelegate.data != data ||
      oldDelegate.profile != profile ||
      oldDelegate.axis != axis;
}
