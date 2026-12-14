/// Художник профиля трассы: высоты, покрытие, погода, метки и линейка.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import '../gpx/elevation_profile.dart';
import '../map/manual_coverage_mark.dart';
import 'elevation_chart_models.dart';
import 'environment_data.dart';

class ElevationProfilePainter extends CustomPainter {
  ElevationProfilePainter({
    required this.profile,
    required this.fromKm,
    required this.toKm,
    required this.markers,
    this.touchKm,
    this.environment,
    this.surfaceRuns,
    this.manualMarks = const <ManualCoverageMark>[],
    this.showAuxiliaryLabels = false,
    this.fillColor,
    this.showWeatherBand = true,
    this.showDistanceLabels = true,
    this.showBackupBadge = false,
    this.hasElevation = true,
  });

  final List<ProfilePoint> profile;
  final double fromKm;
  final double toKm;
  final List<ElevationMarker> markers;
  final double? touchKm;

  /// Покрытие, мокрость, болота, броды и погода. `null` — слой не рисуется.
  final EnvironmentData? environment;

  /// Участки покрытия с ручными метками. `null` — берём из [environment].
  final List<SurfaceRun>? surfaceRuns;

  /// Ручные метки покрытия. Рисуются пунктиром цветом типа.
  final List<ManualCoverageMark> manualMarks;

  /// Подписи дополнительных отметок показываем только в выбранном сегменте.
  final bool showAuxiliaryLabels;

  /// Полупрозрачная заливка под профилем: преобладающий цвет крутизны.
  /// `null` — без заливки (обычный профиль окна).
  final Color? fillColor;

  /// Полоса «ощущается как» у верхнего края. В погодном графике она лишняя:
  /// температура и пунктир уже нарисованы отдельной панелью.
  final bool showWeatherBand;

  /// Подписи километров внутри полотна. В графике ось общая и рисуется под
  /// профилем, поэтому внутренние подписи отключаются.
  final bool showDistanceLabels;

  /// Активен резервный слот: в углу профиля красная метка «Резерв».
  final bool showBackupBadge;

  /// В треке есть настоящие высоты. `false` — рисуем условную ровную линию
  /// по центру и не подписываем выдуманные метры.
  final bool hasElevation;

  @override
  void paint(Canvas canvas, Size size) {
    if (profile.isEmpty || toKm <= fromKm) return;
    final visible = profileBetween(profile, fromKm, toKm);
    if (visible.isEmpty) return;

    var minE = visible.first.eleM;
    var maxE = visible.first.eleM;
    for (final p in visible) {
      minE = math.min(minE, p.eleM);
      maxE = math.max(maxE, p.eleM);
    }
    final altStep = altitudeGridStep(maxE - minE);
    final floorE = (minE / altStep).floor() * altStep;
    final topE = (maxE / altStep).ceil() * altStep;
    final rangeE = math.max(1.0, topE - floorE);

    double xOf(double km) => (km - fromKm) / (toKm - fromKm) * size.width;
    // Без высот линия условная: ставим её по центру, а не у нижнего края,
    // где она сливается с покрытием и подписями километров.
    final flatLineY = size.height * 0.5;
    double yOf(double ele) => hasElevation
        ? size.height - (ele - floorE) / rangeE * size.height
        : flatLineY;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Погодная полоса — за сеткой и профилем, у верхнего края.
    if (showWeatherBand) _paintWeatherBand(canvas, size, xOf);

    // Заливка под линией — цвет преобладающей крутизны подъёмов.
    final fill = fillColor;
    if (fill != null) {
      final path = Path()
        ..moveTo(xOf(visible.first.km), size.height)
        ..lineTo(xOf(visible.first.km), yOf(visible.first.eleM));
      for (final point in visible.skip(1)) {
        path.lineTo(xOf(point.km), yOf(point.eleM));
      }
      path
        ..lineTo(xOf(visible.last.km), size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = fill.withValues(alpha: 0.30));
    }

    _paintGrid(
      canvas,
      size,
      floorE,
      topE,
      altStep,
      xOf,
      yOf,
      showAltitudeAxis: hasElevation,
      flatLineY: hasElevation ? null : flatLineY,
    );

    // Низ графика: болото, мокрость и линия покрытия.
    _paintSurfaceOverlays(canvas, size, xOf);
    _paintFords(canvas, size, xOf, profile, yOf);
    _paintManualMarks(canvas, size, xOf);

    // Линия по сегментам с цветом класса крутизны.
    final paint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < visible.length; i++) {
      final a = visible[i - 1];
      final b = visible[i];
      paint.color = gradeColor(gradeBand(b.gradeFraction));
      canvas.drawLine(
        Offset(xOf(a.km), yOf(a.eleM)),
        Offset(xOf(b.km), yOf(b.eleM)),
        paint,
      );
    }

    _paintMarkers(canvas, size, xOf, yOf);

    final touch = touchKm;
    if (touch != null && touch >= fromKm && touch <= toKm) {
      final x = xOf(touch);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = Colors.white70
          ..strokeWidth = 1,
      );
    }

    if (showBackupBadge) {
      _paintBackupBadge(canvas, size, visible, xOf, yOf);
    }
    canvas.restore();
  }

  /// Красная метка «Резерв» в левом верхнем углу профиля.
  ///
  /// Если есть погодная полоса, метка стоит сразу под ней. Иначе — в левом
  /// верхнем углу; если угол занят линией профиля или подписью ПП, метка
  /// уходит вниз — над подписями километров. Цвет остаётся заметным и там.
  void _paintBackupBadge(
    Canvas canvas,
    Size size,
    List<ProfilePoint> visible,
    double Function(double) xOf,
    double Function(double) yOf,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: AppStrings.elevationChartBackup,
        style: const TextStyle(
          color: AppColors.danger,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    const pad = 4.0;
    final topRect = Rect.fromLTWH(pad, pad, tp.width, tp.height);
    final bandHeight = _weatherBandHeight(size);
    final offset = backupBadgeOffset(
      size: size,
      badgeSize: Size(tp.width, tp.height),
      weatherBandHeight: bandHeight,
      topLeftFree: _backupBadgeTopFree(topRect, visible, xOf, yOf),
    );
    tp.paint(canvas, offset);
  }

  /// Высота погодной полосы, если она рисуется. `0` — полосы нет.
  double _weatherBandHeight(Size size) {
    final env = environment;
    if (!showWeatherBand ||
        env == null ||
        !env.hasForecast ||
        env.weather.isEmpty) {
      return 0;
    }
    return math.min(18.0, size.height * 0.12);
  }

  /// Свободен ли левый верхний угол под метку резервного трека.
  bool _backupBadgeTopFree(
    Rect rect,
    List<ProfilePoint> visible,
    double Function(double) xOf,
    double Function(double) yOf,
  ) {
    // Подписи ПП идут по верхнему краю от вертикальной линии.
    for (final marker in markers) {
      if (!marker.isCheckpoint || marker.label.isEmpty) continue;
      if (marker.km < fromKm || marker.km > toKm) continue;
      final x = xOf(marker.km);
      if (x > rect.right) continue;
      return false;
    }

    // Линия профиля проходит через угол.
    for (final point in visible) {
      final x = xOf(point.km);
      if (x > rect.right) break;
      if (x < rect.left) continue;
      final y = yOf(point.eleM);
      if (y >= rect.top - 2 && y <= rect.bottom + 2) return false;
    }
    return true;
  }

  /// Полупрозрачная полоса по `apparent_temperature`. Нет прогноза — нет
  /// полосы: климатические нормы не выдаём за погоду.
  void _paintWeatherBand(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
  ) {
    final env = environment;
    if (env == null || !env.hasForecast || env.weather.isEmpty) return;
    final samples = [...env.weather]
      ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    final bandHeight = math.min(18.0, size.height * 0.12);
    for (var i = 0; i < samples.length; i++) {
      final sample = samples[i];
      final km = sample.distanceM / 1000;
      final prevKm = i == 0 ? fromKm : samples[i - 1].distanceM / 1000;
      final nextKm = i == samples.length - 1
          ? toKm
          : samples[i + 1].distanceM / 1000;
      final left = math.max(fromKm, (prevKm + km) / 2);
      final right = math.min(toKm, (km + nextKm) / 2);
      if (right <= left) continue;
      final paint = Paint()
        ..color = apparentTemperatureColor(sample.apparentC)
            .withValues(alpha: 0.35);
      canvas.drawRect(
        Rect.fromLTRB(xOf(left), 0, xOf(right), bandHeight),
        paint,
      );
    }
  }

  /// Низ графика: широкая полоса болота, синяя линия мокрости и линия
  /// покрытия. Высота фиксированная, чтобы не отнимать место у профиля.
  void _paintSurfaceOverlays(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
  ) {
    final runs = surfaceRuns ?? environment?.surface;
    if (runs == null || runs.isEmpty) return;

    final bottom = size.height;
    const bogTop = 13.0;
    const bogBottom = 7.0;
    const wetnessY = 5.0;
    const surfaceY = 1.5;

    for (final run in runs) {
      final startKm = run.startM / 1000;
      final endKm = run.endM / 1000;
      if (endKm < fromKm || startKm > toKm) continue;
      final left = xOf(math.max(fromKm, startKm));
      final right = xOf(math.min(toKm, endKm));
      if (right <= left) continue;

      if (run.isBog) {
        canvas.drawRect(
          Rect.fromLTRB(left, bottom - bogTop, right, bottom - bogBottom),
          Paint()..color = const Color(0xFF6D4C41).withValues(alpha: 0.55),
        );
      }

      canvas.drawLine(
        Offset(left, bottom - wetnessY),
        Offset(right, bottom - wetnessY),
        Paint()
          ..color = wetnessOverlayColor(run.wetness)
          ..strokeWidth = 1.6,
      );
      canvas.drawLine(
        Offset(left, bottom - surfaceY),
        Offset(right, bottom - surfaceY),
        Paint()
          ..color = surfaceOverlayColor(run.type)
          ..strokeWidth = 4.8,
      );
    }
  }

  /// Броды: тонкая линия от низа графика до линии профиля. Сплошная —
  /// подтверждённый, пунктир — возможный. Выше профиля линия не идёт.
  void _paintFords(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
    List<ProfilePoint> points,
    double Function(double) yOf,
  ) {
    final env = environment;
    if (env == null || env.fords.isEmpty) return;
    for (final ford in env.fords) {
      final km = ford.distanceM / 1000;
      if (km < fromKm || km > toKm) continue;
      final eleM = _elevationAtKm(points, km);
      if (eleM == null) continue;
      final x = xOf(km);
      final paint = Paint()
        ..color = const Color(0xFF40C4FF)
        ..strokeWidth = 1;
      final from = Offset(x, yOf(eleM));
      final to = Offset(x, size.height);
      if (ford.confirmed) {
        canvas.drawLine(from, to, paint);
      } else {
        _drawDashedLine(canvas, from, to, paint);
      }
    }
  }

  /// Высота профиля в километраже [km] линейной интерполяцией между
  /// соседними точками. `null`, если точек нет.
  double? _elevationAtKm(List<ProfilePoint> points, double km) {
    if (points.isEmpty) return null;
    if (km <= points.first.km) return points.first.eleM;
    if (km >= points.last.km) return points.last.eleM;
    for (var i = 1; i < points.length; i++) {
      final b = points[i];
      if (b.km < km) continue;
      final a = points[i - 1];
      final span = b.km - a.km;
      if (span <= 0) return b.eleM;
      final t = (km - a.km) / span;
      return a.eleM + (b.eleM - a.eleM) * t;
    }
    return points.last.eleM;
  }

  /// Ручные метки: пунктир цветом типа поверх автоматических слоёв.
  void _paintManualMarks(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
  ) {
    if (manualMarks.isEmpty) return;
    for (final mark in manualMarks) {
      final distanceM = mark.distanceM;
      if (distanceM == null || !mark.isValid) continue;
      final km = distanceM / 1000;
      if (km < fromKm || km > toKm) continue;
      final paint = Paint()
        ..color = mark.kind.color
        ..strokeWidth = 2.4;
      final x = xOf(km);
      final endM = mark.toDistanceM;
      if (endM != null) {
        // Участок: полупрозрачная полоса и пунктирные границы.
        final endKm = endM / 1000;
        if (endKm < fromKm || km > toKm) continue;
        final left = xOf(math.max(km, fromKm));
        final right = xOf(math.min(endKm, toKm));
        canvas.drawRect(
          Rect.fromLTRB(left, 0, right, size.height),
          Paint()..color = mark.kind.color.withValues(alpha: 0.16),
        );
        for (final edge in [left, right]) {
          _drawDashedLine(
            canvas,
            Offset(edge, 0),
            Offset(edge, size.height),
            paint,
            dash: 6,
            gap: 3,
          );
        }
        continue;
      }
      _drawDashedLine(
        canvas,
        Offset(x, 0),
        Offset(x, size.height),
        paint,
        dash: 6,
        gap: 3,
      );
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset from,
    Offset to,
    Paint paint, {
    double dash = 4,
    double gap = 4,
  }) {
    final delta = to - from;
    final length = delta.distance;
    if (length <= 0) return;
    final direction = delta / length;
    var travelled = 0.0;
    while (travelled < length) {
      final end = math.min(travelled + dash, length);
      canvas.drawLine(
        from + direction * travelled,
        from + direction * end,
        paint,
      );
      travelled = end + gap;
    }
  }

  void _paintGrid(
    Canvas canvas,
    Size size,
    double floorE,
    double topE,
    double altStep,
    double Function(double) xOf,
    double Function(double) yOf, {
    required bool showAltitudeAxis,
    double? flatLineY,
  }) {
    final grid = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1;
    if (showAltitudeAxis) {
      for (var e = floorE; e <= topE + 0.001; e += altStep) {
        final y = yOf(e);
        canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
        _text(canvas, '${e.round()}', Offset(2, y - 12), 10);
      }
    } else if (flatLineY != null) {
      // Одна опорная линия без подписи метров: высота в треке неизвестна.
      canvas.drawLine(
        Offset(0, flatLineY),
        Offset(size.width, flatLineY),
        grid,
      );
    }
    final kmStep = distanceGridStep(toKm - fromKm);
    final firstKm = (fromKm / kmStep).ceil() * kmStep;
    for (var km = firstKm; km <= toKm + 0.001; km += kmStep) {
      final x = xOf(km);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      if (!showDistanceLabels) continue;
      _text(
        canvas,
        AppStrings.elevationChartAxisKm(
          km.toStringAsFixed(km % 1 == 0 ? 0 : 1),
        ),
        Offset(x + 2, size.height - 14),
        10,
      );
    }
  }

  void _paintMarkers(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
    double Function(double) yOf,
  ) {
    final auxiliaryLabels = <(double x, String label)>[];
    for (final m in markers) {
      if (m.km < fromKm || m.km > toKm) continue;
      final x = xOf(m.km);
      final auxiliary = !m.isCheckpoint;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = auxiliary
              ? Colors.white38
              : Colors.amberAccent.withValues(alpha: 0.7)
          ..strokeWidth = 1,
      );
      if (m.label.isEmpty) continue;
      if (!auxiliary) {
        _text(canvas, m.label, Offset(x + 2, 2), 10, color: Colors.amberAccent);
      } else if (showAuxiliaryLabels) {
        auxiliaryLabels.add((x, m.label));
      }
    }

    // Подписи дополнительных точек идут вдоль вертикальной линии.
    // Близкие точки разводим по разные стороны, чтобы подписи не накладывались.
    auxiliaryLabels.sort((a, b) => a.$1.compareTo(b.$1));
    var lastX = double.negativeInfinity;
    var toRight = false;
    for (final entry in auxiliaryLabels) {
      final x = entry.$1;
      toRight = nextAuxiliaryLabelSide(x, lastX, toRight);
      lastX = x;
      // Если профиль в этом месте проходит низко, подпись уходит вверх,
      // чтобы не пересекать линию. Сверху отступаем от подписей ПП.
      final kmAtX = fromKm + (x / size.width) * (toKm - fromKm);
      final linePoint = nearestProfilePoint(profile, kmAtX);
      final lineY = linePoint == null ? size.height : yOf(linePoint.eleM);
      final atTop = lineY > size.height * 0.72;
      canvas.save();
      canvas.translate(x + (toRight ? 4 : -4), atTop ? 24 : size.height - 28);
      canvas.rotate(atTop ? math.pi / 2 : -math.pi / 2);
      _text(
        canvas,
        entry.$2,
        Offset.zero,
        10,
        color: Colors.white70,
        maxWidth: size.height - 48,
      );
      canvas.restore();
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    double size, {
    Color color = Colors.white70,
    double? maxWidth,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: size),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: maxWidth == null ? null : '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(ElevationProfilePainter old) =>
      old.fromKm != fromKm ||
      old.toKm != toKm ||
      old.touchKm != touchKm ||
      !identical(old.profile, profile) ||
      !identical(old.environment, environment) ||
      old.markers.length != markers.length ||
      old.showAuxiliaryLabels != showAuxiliaryLabels ||
      old.fillColor != fillColor ||
      old.showWeatherBand != showWeatherBand ||
      old.showDistanceLabels != showDistanceLabels ||
      old.showBackupBadge != showBackupBadge ||
      old.hasElevation != hasElevation;
}

/// Смещение метки «Резерв» в координатах профиля.
///
/// Если есть погодная полоса, метка стоит сразу под ней. Иначе — в левом
/// верхнем углу, если он свободен; занятый угол уводит метку вниз, над
/// подписями километров.
@visibleForTesting
Offset backupBadgeOffset({
  required Size size,
  required Size badgeSize,
  required double weatherBandHeight,
  required bool topLeftFree,
  double pad = 4,
}) {
  if (weatherBandHeight > 0) {
    final bottom = size.height - badgeSize.height - 2;
    return Offset(pad, math.max(0.0, math.min(weatherBandHeight + 2, bottom)));
  }
  if (topLeftFree) return Offset(pad, pad);
  // В узкой встроенной полосе подписи километров уже некуда девать —
  // прижимаем метку к нижнему краю.
  final aboveLabels = size.height - 18 - badgeSize.height;
  return Offset(
    pad,
    aboveLabels >= 14 ? aboveLabels : size.height - badgeSize.height - 2,
  );
}

/// Данные для карты, собранные экраном таблицы.
