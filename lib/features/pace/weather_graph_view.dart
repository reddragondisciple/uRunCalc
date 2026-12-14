/// Второй вид погодного блока в профиле трассы: график по дистанции, по
/// образцу yr.no. Температура, осадки, почва со снегом и ветер на общей оси
/// километров; рельеф остаётся внизу окна отдельным блоком.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../gpx/elevation_profile.dart';
import 'environment_data.dart';
import 'race_time.dart';
import 'weather_chart.dart';
import 'weather_summary.dart';

/// Отметка ПП на графике: вертикальная линия на километраже.
class WeatherGraphCheckpoint {
  const WeatherGraphCheckpoint({required this.km, required this.label});

  final double km;
  final String label;
}

/// Погодный график: панели с общей осью километров и строка значений.
class WeatherGraph extends StatelessWidget {
  const WeatherGraph({
    super.key,
    required this.environment,
    required this.fromKm,
    required this.toKm,
    required this.checkpoints,
    required this.touchKm,
    required this.onTouchKm,
    required this.onSwipeBack,
    this.sourceLabel,
  });

  final EnvironmentData? environment;

  /// Название источника погоды: подпись в углу панели температуры.
  final String? sourceLabel;
  final double fromKm;
  final double toKm;
  final List<WeatherGraphCheckpoint> checkpoints;
  final double? touchKm;
  final ValueChanged<double> onTouchKm;

  /// Свайп по строке значений возвращает текстовый вид погоды.
  final VoidCallback onSwipeBack;

  @override
  Widget build(BuildContext context) {
    final samples = environment?.weather ?? const <WeatherSample>[];
    if (samples.isEmpty || toKm <= fromKm) {
      return Center(
        child: Text(
          AppStrings.weatherGraphNoData,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        double kmAt(double dx) {
          if (constraints.maxWidth <= 0 || toKm <= fromKm) return fromKm;
          final ratio = (dx / constraints.maxWidth).clamp(0.0, 1.0);
          return fromKm + ratio * (toKm - fromKm);
        }

        return Column(
          children: [
            Expanded(
              child: GestureDetector(
                key: const ValueKey('weather-graph-canvas'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) =>
                    onTouchKm(kmAt(details.localPosition.dx)),
                onHorizontalDragUpdate: (details) =>
                    onTouchKm(kmAt(details.localPosition.dx)),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: WeatherGraphPainter(
                    samples: samples,
                    fromKm: fromKm,
                    toKm: toKm,
                    checkpoints: checkpoints,
                    touchKm: touchKm,
                    snowRuns: environment?.snow ?? const <SnowEstimate>[],
                    sourceLabel: sourceLabel,
                  ),
                ),
              ),
            ),
            GestureDetector(
              key: const ValueKey('weather-graph-readout'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0).abs() > 200) {
                  onSwipeBack();
                }
              },
              child: _GraphReadout(
                samples: samples,
                snowRuns: environment?.snow ?? const <SnowEstimate>[],
                touchKm: touchKm,
                offsetMinutes: environment?.settings.startOffsetMinutes,
                zoneId: environment?.settings.startZoneId,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  touchKm == null
                      ? AppStrings.weatherGraphTapHint
                      : AppStrings.weatherGraphSwipeToText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Две строки значений в выбранной точке.
class _GraphReadout extends StatelessWidget {
  const _GraphReadout({
    required this.samples,
    required this.snowRuns,
    required this.touchKm,
    this.offsetMinutes,
    this.zoneId,
  });

  final List<WeatherSample> samples;
  final List<SnowEstimate> snowRuns;
  final double? touchKm;
  final int? offsetMinutes;
  final String? zoneId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(fontSize: 10);
    final km = touchKm;
    final reading = km == null ? null : weatherAtDistance(samples, km * 1000);
    String first;
    String second;
    if (km == null || reading == null) {
      first = AppStrings.weatherGraphTapHint;
      second = '';
    } else {
      String signed(double value) {
        final rounded = value.round();
        return rounded > 0 ? '+$rounded' : '$rounded';
      }

      first = AppStrings.weatherGraphPoint(
        km: km.toStringAsFixed(1),
        time: reading.timeUtc == null
            ? '—'
            : AppStrings.weatherDayClock(
                raceLocalFromUtc(
                  reading.timeUtc!,
                  offsetMinutes,
                  zoneId: zoneId,
                ),
              ),
        temp: signed(reading.tempC),
        apparent: signed(reading.apparentC),
      );
      final direction = reading.windDirectionDeg == null
          ? null
          : AppStrings.weatherWindDirection(reading.windDirectionDeg!);
      second = AppStrings.weatherGraphConditions(
        precip: _decimal(reading.precipMm, 1),
        soil:
            soilMoistureHiddenAt(
              tempC: reading.tempC,
              snowDepthM: reading.snowDepthM ?? 0,
            )
            ? null
            : _decimal(reading.soilMoistureEff ?? 0, 2),
        snow: _decimal(
          effectiveSnowDepthAtDistance(
                snowRuns,
                km * 1000,
                reading.snowDepthM ?? 0,
              ) *
              100,
          0,
        ),
        wind: AppStrings.weatherWindSpeedFromKmh(reading.windKmh),
      );
      if (direction != null) second = '$second $direction';
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            first,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (second.isNotEmpty)
            Text(
              second,
              style: style?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }

  static String _decimal(double value, int digits) =>
      value.toStringAsFixed(digits);
}

/// Painter панелей. Ось X общая: километры от [fromKm] до [toKm].
class WeatherGraphPainter extends CustomPainter {
  WeatherGraphPainter({
    required this.samples,
    required this.fromKm,
    required this.toKm,
    required this.checkpoints,
    required this.touchKm,
    this.snowRuns = const [],
    this.sourceLabel,
  });

  final List<WeatherSample> samples;
  final double fromKm;
  final double toKm;
  final List<WeatherGraphCheckpoint> checkpoints;
  final double? touchKm;

  /// Оценки снега по участкам: учитывают расчистку и укатку.
  final List<SnowEstimate> snowRuns;

  /// Источник погоды: подпись в свободном углу панели температуры.
  final String? sourceLabel;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty || toKm <= fromKm || size.height < 80) return;
    final visible = visibleSamples(samples, fromKm, toKm);
    if (visible.isEmpty) return;

    double xOf(double km) => (km - fromKm) / (toKm - fromKm) * size.width;

    // Геометрия панелей: символы, четыре панели с заголовками и зазорами.
    const gap = 6.0;
    final symbolsH = math.min(28.0, size.height * 0.08);
    final plots = size.height - symbolsH - gap - 4 * _titleH - 3 * gap;
    if (plots < 80) return;
    final tempH = plots * 0.38;
    final precipH = plots * 0.11;
    final soilH = plots * 0.255;
    final windH = plots * 0.255;

    var top = symbolsH + gap + 6;
    final tempTop = top + _titleH;
    top = tempTop + tempH + gap;
    final precipTop = top + _titleH;
    top = precipTop + precipH + gap;
    final soilTop = top + _titleH;
    top = soilTop + soilH + gap;
    final windTop = top + _titleH;
    final windBottom = windTop + windH;

    // Ночь — под всеми слоями, с подписью у нижней кромки.
    for (final span in nightSpans(samples)) {
      final left = xOf(math.max(fromKm, span.fromKm));
      final right = xOf(math.min(toKm, span.toKm));
      if (right <= left) continue;
      canvas.drawRect(
        Rect.fromLTRB(left, tempTop - _titleH, right, windBottom),
        Paint()..color = const Color(0xFF3F51B5).withValues(alpha: 0.24),
      );
    }

    // Вертикальная сетка и линии ПП.
    final kmStep = distanceGridStep(toKm - fromKm);
    for (var km = (fromKm / kmStep).ceil() * kmStep; km <= toKm; km += kmStep) {
      final x = xOf(km);
      canvas.drawLine(
        Offset(x, tempTop),
        Offset(x, windBottom),
        Paint()..color = Colors.white.withValues(alpha: 0.06),
      );
    }
    for (final checkpoint in checkpoints) {
      if (checkpoint.km < fromKm || checkpoint.km > toKm) continue;
      final x = xOf(checkpoint.km);
      _dashedLine(
        canvas,
        Offset(x, tempTop),
        Offset(x, windBottom),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.16)
          ..strokeWidth = 1,
        dash: 3,
        gap: 3,
      );
    }

    // Символы погоды над температурой.
    _paintSymbols(canvas, size, visible, xOf, symbolsH);

    // --- температура ---
    final temps = [
      for (final sample in visible) ...[sample.tempC, sample.apparentC],
    ];
    final tempAxis = temperatureAxis(temps);
    final tempMin = visible.map((s) => s.tempC).reduce(math.min);
    final tempMax = visible.map((s) => s.tempC).reduce(math.max);
    _panelTitle(
      canvas,
      '${AppStrings.weatherGraphTemperature} · '
      '${_signed(tempMin)}…${_signed(tempMax)}',
      Offset(2, tempTop - _titleH + 1),
      trailing: AppStrings.weatherGraphApparentLegend,
      trailingWidth: size.width,
    );
    _paintGrid(canvas, size, tempAxis, tempTop, tempH, (v) {
      return '${v > 0 ? '+' : ''}${v.round()}';
    });
    if (tempAxis.min < 0 && tempAxis.max > 0) {
      final y = tempTop + tempH * (1 - tempAxis.fraction(0));
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()..color = Colors.white.withValues(alpha: 0.24),
      );
    }
    _clipPaint(
      canvas,
      Rect.fromLTRB(0, tempTop, size.width, tempTop + tempH),
      () {
        for (var i = 1; i < visible.length; i++) {
          final a = visible[i - 1];
          final b = visible[i];
          final color = temperatureLineColor((a.tempC + b.tempC) / 2);
          canvas.drawLine(
            Offset(
              xOf(a.distanceM / 1000),
              _y(tempAxis, a.tempC, tempTop, tempH),
            ),
            Offset(
              xOf(b.distanceM / 1000),
              _y(tempAxis, b.tempC, tempTop, tempH),
            ),
            Paint()
              ..color = color
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round,
          );
        }
        // «Ощущается» — тот же цвет, но пунктиром и бледнее.
        for (var i = 1; i < visible.length; i++) {
          final a = visible[i - 1];
          final b = visible[i];
          _dashedLine(
            canvas,
            Offset(
              xOf(a.distanceM / 1000),
              _y(tempAxis, a.apparentC, tempTop, tempH),
            ),
            Offset(
              xOf(b.distanceM / 1000),
              _y(tempAxis, b.apparentC, tempTop, tempH),
            ),
            Paint()
              ..color = temperatureLineColor((a.apparentC + b.apparentC) / 2)
                  .withValues(alpha: 0.85)
              ..strokeWidth = 1.4,
            dash: 4,
            gap: 3,
          );
        }
      },
    );

    // Источник погоды подписываем в свободном углу панели температуры:
    // сверху справа, а если линия там в верхней половине — снизу справа.
    final source = sourceLabel;
    if (source != null && source.isNotEmpty) {
      final rightBand = toKm - (toKm - fromKm) * 0.15;
      final highRight = visible.any(
        (sample) =>
            sample.distanceM / 1000 >= rightBand &&
            tempAxis.fraction(math.max(sample.tempC, sample.apparentC)) > 0.5,
      );
      _text(
        canvas,
        source,
        Offset(size.width - 4, highRight ? tempTop + tempH - 13 : tempTop + 2),
        9,
        Colors.white70,
        align: TextAlign.right,
        background: true,
      );
    }

    // --- осадки ---
    final barsList = precipitationBars(visible);
    final maxMm = barsList.isEmpty
        ? 0.0
        : barsList.map((bar) => bar.mm).reduce(math.max);
    final precipAxis = precipitationAxis(maxMm);
    _panelTitle(
      canvas,
      '${AppStrings.weatherGraphPrecipitation} · '
      '${maxMm <= 0 ? '0' : 'до ${_decimal(maxMm, 1)}'}',
      Offset(2, precipTop - _titleH + 1),
    );
    _paintGrid(
      canvas,
      size,
      precipAxis,
      precipTop,
      precipH,
      (v) => v == 0 ? '0' : _decimal(v, v < 1 ? 1 : 0),
      maxLabels: 3,
    );
    _clipPaint(
      canvas,
      Rect.fromLTRB(0, precipTop, size.width, precipTop + precipH),
      () {
        for (final bar in barsList) {
          final left = xOf(math.max(fromKm, bar.fromKm));
          final right = xOf(math.min(toKm, bar.toKm));
          if (right <= left) continue;
          final height = precipH * precipAxis.fraction(bar.mm);
          if (height <= 0.4) continue;
          canvas.drawRect(
            Rect.fromLTRB(
              left + 0.5,
              precipTop + precipH - height,
              right - 0.5,
              precipTop + precipH,
            ),
            Paint()..color = const Color(0xFF4FC3F7).withValues(alpha: 0.55),
          );
        }
      },
    );

    // --- почва и снег ---
    // Под морозом и основательным сугробом влажность почвы недостоверна:
    // в этих точках линию не рисуем. Если скрыт весь видимый участок, панель
    // целиком отдаём снегу — двум линиям, прогнозу и после укатки.
    final soilHidden = [
      for (final sample in visible) soilMoistureHidden(sample),
    ];
    final showSoil = soilHidden.contains(false);
    final soilValues = [
      for (var i = 0; i < visible.length; i++)
        if (!soilHidden[i]) visible[i].soilMoistureEff,
    ];
    final soilAx = soilAxis(soilValues);
    final snowCm = [
      for (final sample in visible) effectiveSnowDepthM(sample, snowRuns) * 100,
    ];
    final rawSnowCm = [for (final sample in visible) sample.snowDepthM * 100];
    final effMin = snowCm.reduce(math.min);
    final effMax = snowCm.reduce(math.max);
    final rawMin = rawSnowCm.reduce(math.min);
    final rawMax = rawSnowCm.reduce(math.max);
    final snowMax = math.max(effMax, rawMax);
    final showRawSnow = _differs(snowCm, rawSnowCm);
    final snowAx = snowAxis(snowMax);
    final showSnow = snowMax >= 0.5;
    // Подпись описывает заливку (после расчистки); если расчищено в ноль —
    // показываем сырую глубину, которая осталась пунктиром.
    final labelMin = effMax >= 0.5 ? effMin : rawMin;
    final labelMax = effMax >= 0.5 ? effMax : rawMax;

    final snowPart = showSnow
        ? ' · ${AppStrings.weatherGraphSnow} '
              '${labelMin.round()}…${labelMax.round()} '
              '${AppStrings.weatherGraphSnowUnit}'
        : '';
    final String panelTitle;
    if (showSoil) {
      panelTitle =
          '${AppStrings.weatherGraphSoil} · '
          '${_decimal(soilValues.reduce(math.min), 2)}…'
          '${_decimal(soilValues.reduce(math.max), 2)}$snowPart';
    } else {
      panelTitle =
          '${AppStrings.weatherGraphSnowTitle} · '
          '${labelMin.round()}…${labelMax.round()} '
          '${AppStrings.weatherGraphSnowUnit}';
    }
    _panelTitle(canvas, panelTitle, Offset(2, soilTop - _titleH + 1));
    if (showSoil) {
      _paintGrid(
        canvas,
        size,
        soilAx,
        soilTop,
        soilH,
        (v) => _decimal(v, 2),
        maxLabels: 4,
      );
    }
    if (showSnow) {
      final bandTop = showSoil ? soilTop + soilH * 0.48 : soilTop;
      final bandH = soilTop + soilH - bandTop;
      final path = Path()..moveTo(0, soilTop + soilH);
      for (var i = 0; i < visible.length; i++) {
        final x = xOf(visible[i].distanceM / 1000);
        final y = bandTop + bandH * (1 - snowAx.fraction(snowCm[i]));
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, soilTop + soilH)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = const Color(0xFFE1F5FE).withValues(alpha: 0.22),
      );
      _clipPaint(
        canvas,
        Rect.fromLTRB(0, bandTop, size.width, soilTop + soilH),
        () {
          for (var i = 1; i < visible.length; i++) {
            final a = visible[i - 1];
            final b = visible[i];
            canvas.drawLine(
              Offset(
                xOf(a.distanceM / 1000),
                bandTop + bandH * (1 - snowAx.fraction(snowCm[i - 1])),
              ),
              Offset(
                xOf(b.distanceM / 1000),
                bandTop + bandH * (1 - snowAx.fraction(snowCm[i])),
              ),
              Paint()
                ..color = const Color(0xFFB3E5FC).withValues(alpha: 0.9)
                ..strokeWidth = 1.4,
            );
          }
        },
      );
      if (showRawSnow) {
        // Сырая глубина из модели: без расчистки и укатки.
        _clipPaint(
          canvas,
          Rect.fromLTRB(0, bandTop, size.width, soilTop + soilH),
          () {
            for (var i = 1; i < visible.length; i++) {
              _dashedLine(
                canvas,
                Offset(
                  xOf(visible[i - 1].distanceM / 1000),
                  bandTop + bandH * (1 - snowAx.fraction(rawSnowCm[i - 1])),
                ),
                Offset(
                  xOf(visible[i].distanceM / 1000),
                  bandTop + bandH * (1 - snowAx.fraction(rawSnowCm[i])),
                ),
                Paint()
                  ..color = const Color(0xFFE1F5FE).withValues(alpha: 0.45)
                  ..strokeWidth = 1,
                dash: 3,
                gap: 3,
              );
            }
          },
        );
      }
      // Шкала снега справа внутри панели.
      _text(
        canvas,
        '${snowAx.max.round()} ${AppStrings.weatherGraphSnowUnit}',
        Offset(size.width - 4, bandTop + 6),
        8.5,
        const Color(0xFFB3E5FC),
        align: TextAlign.right,
        background: true,
      );
    }
    if (showSoil) {
      _clipPaint(
        canvas,
        Rect.fromLTRB(0, soilTop, size.width, soilTop + soilH),
        () {
          for (var i = 1; i < visible.length; i++) {
            // Разрыв на участках, где почва скрыта под снегом.
            if (soilHidden[i - 1] || soilHidden[i]) continue;
            final a = visible[i - 1];
            final b = visible[i];
            canvas.drawLine(
              Offset(
                xOf(a.distanceM / 1000),
                _y(soilAx, a.soilMoistureEff, soilTop, soilH),
              ),
              Offset(
                xOf(b.distanceM / 1000),
                _y(soilAx, b.soilMoistureEff, soilTop, soilH),
              ),
              Paint()
                ..color = const Color(0xFFA1887F)
                ..strokeWidth = 2.6
                ..strokeCap = StrokeCap.round,
            );
          }
        },
      );
    }

    // --- ветер ---
    final winds = [for (final sample in visible) sample.windKmh / 3.6];
    final windAx = windAxis(winds.reduce(math.max));
    _panelTitle(
      canvas,
      '${AppStrings.weatherGraphWind} · '
      '${_decimal(winds.reduce(math.min), 1)}…'
      '${_decimal(winds.reduce(math.max), 1)}',
      Offset(2, windTop - _titleH + 1),
    );
    _paintGrid(
      canvas,
      size,
      windAx,
      windTop,
      windH,
      (v) => '${v.round()}',
      maxLabels: 5,
    );
    _clipPaint(
      canvas,
      Rect.fromLTRB(0, windTop, size.width, windTop + windH),
      () {
        for (var i = 1; i < visible.length; i++) {
          final a = visible[i - 1];
          final b = visible[i];
          canvas.drawLine(
            Offset(
              xOf(a.distanceM / 1000),
              _y(windAx, a.windKmh / 3.6, windTop, windH),
            ),
            Offset(
              xOf(b.distanceM / 1000),
              _y(windAx, b.windKmh / 3.6, windTop, windH),
            ),
            Paint()
              ..color = const Color(0xFF4CAF50)
              ..strokeWidth = 2
              ..strokeCap = StrokeCap.round,
          );
        }
      },
    );
    // Стрелки направления: 0° — вверх, как ⬆️ в текстовом блоке.
    final arrowStep = math.max(1, (visible.length / (size.width / 46)).ceil());
    for (var i = 0; i < visible.length; i += arrowStep) {
      final sample = visible[i];
      final direction = sample.windDirectionDeg;
      if (direction == null) continue;
      final x = xOf(sample.distanceM / 1000);
      final y = _y(windAx, sample.windKmh / 3.6, windTop, windH) - 12;
      if (y < windTop - 4) continue;
      _arrow(canvas, Offset(x, y), direction);
    }

    // --- кроссхэйр ---
    final touch = touchKm;
    if (touch != null && touch >= fromKm && touch <= toKm) {
      final x = xOf(touch);
      canvas.drawLine(
        Offset(x, tempTop - _titleH),
        Offset(x, windBottom),
        Paint()..color = Colors.white.withValues(alpha: 0.7),
      );
      final reading = weatherAtDistance(samples, touch * 1000);
      if (reading != null) {
        final soil =
            soilMoistureHiddenAt(
              tempC: reading.tempC,
              snowDepthM: reading.snowDepthM ?? 0,
            )
            ? null
            : reading.soilMoistureEff;
        for (final dot in [
          (reading.tempC, tempAxis, tempTop, tempH),
          if (soil != null) (soil, soilAx, soilTop, soilH),
          (reading.windKmh / 3.6, windAx, windTop, windH),
        ]) {
          canvas.drawCircle(
            Offset(x, _y(dot.$2, dot.$1, dot.$3, dot.$4)),
            3,
            Paint()..color = Colors.white,
          );
        }
      }
    }
  }

  static const double _titleH = 16;

  double _y(ValueAxis axis, double value, double top, double height) =>
      top + height * (1 - axis.fraction(value));

  void _panelTitle(
    Canvas canvas,
    String title,
    Offset at, {
    String? trailing,
    double trailingWidth = 0,
  }) {
    _text(canvas, title, at, 11, Colors.white, bold: true);
    if (trailing == null || trailingWidth <= 0) return;
    // Хвост рисуем, только если он не наезжает на заголовок.
    final trailingWidthPx = _measure(trailing, 9);
    final titleWidthPx = _measure(title, 11, bold: true);
    if (at.dx + titleWidthPx + 8 > trailingWidth - trailingWidthPx - 2) {
      return;
    }
    _text(
      canvas,
      trailing,
      Offset(trailingWidth - 2, at.dy),
      8,
      Colors.white70,
      align: TextAlign.right,
      background: true,
    );
  }

  double _measure(String text, double fontSize, {bool bold = false}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.bold : null,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  void _paintGrid(
    Canvas canvas,
    Size size,
    ValueAxis axis,
    double top,
    double height,
    String Function(double) format, {
    int maxLabels = 6,
  }) {
    final ticks = axis.ticks;
    if (ticks.isEmpty) return;
    // Подписей не больше, чем помещается по высоте и по лимиту панели.
    final allowed = math.max(2, (height / 14).floor());
    final step = math.max(
      1,
      (ticks.length / math.min(maxLabels, allowed)).ceil(),
    );
    for (var i = 0; i < ticks.length; i += step) {
      final value = ticks[i];
      final y = top + height * (1 - axis.fraction(value));
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()..color = Colors.white.withValues(alpha: 0.06),
      );
      final label = format(value);
      final labelY = (y - 5.5).clamp(top, top + height - 11);
      _text(
        canvas,
        label,
        Offset(3, labelY),
        8.5,
        Colors.white.withValues(alpha: 0.9),
        background: true,
      );
    }
  }

  void _paintSymbols(
    Canvas canvas,
    Size size,
    List<WeatherSample> visible,
    double Function(double) xOf,
    double symbolsH,
  ) {
    if (visible.isEmpty) return;
    final targetCount = math.max(1, (size.width / 44).floor());
    final step = math.max(1, (visible.length / targetCount).ceil());
    for (var i = 0; i < visible.length; i += step) {
      final sample = visible[i];
      final symbol = sampleSymbol(sample);
      if (symbol == null) continue;
      final day = isDaylight(sample.timeUtc, sample.lat, sample.lon);
      final glyph = weatherSymbolGlyph(symbol, isDay: day);
      _text(
        canvas,
        glyph,
        Offset(xOf(sample.distanceM / 1000), symbolsH - 3),
        12,
        Colors.white70,
        align: TextAlign.center,
      );
    }
  }

  void _clipPaint(Canvas canvas, Rect rect, VoidCallback body) {
    canvas.save();
    canvas.clipRect(rect);
    body();
    canvas.restore();
  }

  void _arrow(Canvas canvas, Offset at, double degrees) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(degrees * math.pi / 180);
    final paint = Paint()
      ..color = const Color(0xFFA5D6A7).withValues(alpha: 0.8)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(0, 4), const Offset(0, -4), paint);
    canvas.drawLine(const Offset(0, -4), const Offset(-2.4, -0.6), paint);
    canvas.drawLine(const Offset(0, -4), const Offset(2.4, -0.6), paint);
    canvas.restore();
  }

  void _dashedLine(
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

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    double fontSize,
    Color color, {
    TextAlign align = TextAlign.left,
    bool bold = false,
    bool background = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.bold : null,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
    )..layout();
    var dx = at.dx;
    if (align == TextAlign.center) dx -= painter.width / 2;
    if (align == TextAlign.right) dx -= painter.width;
    if (background) {
      // Подпись не теряется на линии графика: тёмная подложка по размеру
      // текста. Она же закрывает пересечение с сеткой.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            dx - 2,
            at.dy - 1,
            painter.width + 4,
            painter.height + 2,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xD9000000),
      );
    }
    painter.paint(canvas, Offset(dx, at.dy));
  }

  String _decimal(double value, int digits) => value.toStringAsFixed(digits);

  bool _differs(List<double> a, List<double> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      if ((a[i] - b[i]).abs() > 0.5) return true;
    }
    return false;
  }

  String _signed(double value) {
    final rounded = value.round();
    return rounded > 0 ? '+$rounded' : '$rounded';
  }

  @override
  bool shouldRepaint(WeatherGraphPainter old) =>
      old.fromKm != fromKm ||
      old.toKm != toKm ||
      old.touchKm != touchKm ||
      old.sourceLabel != sourceLabel ||
      !identical(old.samples, samples);
}

/// Ось под профилем: километры и плановое время с днями недели.
class WeatherTimeAxis extends StatelessWidget {
  const WeatherTimeAxis({
    super.key,
    required this.samples,
    required this.fromKm,
    required this.toKm,
    this.offsetMinutes,
    this.zoneId,
  });

  final List<WeatherSample> samples;
  final double fromKm;
  final double toKm;
  final int? offsetMinutes;
  final String? zoneId;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: CustomPaint(
        size: Size.infinite,
        painter: _WeatherTimeAxisPainter(
          samples: samples,
          fromKm: fromKm,
          toKm: toKm,
          offsetMinutes: offsetMinutes,
          zoneId: zoneId,
        ),
      ),
    );
  }
}

class _WeatherTimeAxisPainter extends CustomPainter {
  _WeatherTimeAxisPainter({
    required this.samples,
    required this.fromKm,
    required this.toKm,
    this.offsetMinutes,
    this.zoneId,
  });

  final List<WeatherSample> samples;
  final double fromKm;
  final double toKm;
  final int? offsetMinutes;
  final String? zoneId;

  @override
  void paint(Canvas canvas, Size size) {
    if (toKm <= fromKm || size.width <= 0) return;
    double xOf(double km) => (km - fromKm) / (toKm - fromKm) * size.width;

    final kmStep = distanceGridStep(toKm - fromKm);
    for (var km = (fromKm / kmStep).ceil() * kmStep; km <= toKm; km += kmStep) {
      _drawText(
        canvas,
        AppStrings.elevationChartAxisKm(
          km.toStringAsFixed(km % 1 == 0 ? 0 : 1),
        ),
        xOf(km),
        0,
        9,
        Colors.white38,
        align: TextAlign.center,
      );
    }
    if (samples.isEmpty) return;
    final sorted = [...samples]
      ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    final targetCount = math.max(2, (size.width / 78).floor());
    final step = (toKm - fromKm) / (targetCount - 1);
    var lastX = double.negativeInfinity;
    for (var i = 0; i < targetCount; i++) {
      final km = fromKm + step * i;
      final sample = _nearest(sorted, km);
      if (sample == null) continue;
      final x = xOf(km);
      if (x - lastX < 62 && i != targetCount - 1) continue;
      lastX = x;
      _drawText(
        canvas,
        AppStrings.weatherDayClock(
          raceLocalFromUtc(sample.timeUtc, offsetMinutes, zoneId: zoneId),
        ),
        x,
        15,
        8.5,
        Colors.white30,
        align: i == 0
            ? TextAlign.left
            : (i == targetCount - 1 ? TextAlign.right : TextAlign.center),
      );
    }
  }

  WeatherSample? _nearest(List<WeatherSample> sorted, double km) {
    WeatherSample? best;
    var bestDelta = double.infinity;
    for (final sample in sorted) {
      final delta = (sample.distanceM / 1000 - km).abs();
      if (delta < bestDelta) {
        best = sample;
        bestDelta = delta;
      }
    }
    return best;
  }

  void _drawText(
    Canvas canvas,
    String text,
    double x,
    double y,
    double fontSize,
    Color color, {
    TextAlign align = TextAlign.left,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = x;
    if (align == TextAlign.center) dx -= painter.width / 2;
    if (align == TextAlign.right) dx -= painter.width;
    painter.paint(canvas, Offset(dx, y));
  }

  @override
  bool shouldRepaint(_WeatherTimeAxisPainter old) =>
      old.fromKm != fromKm ||
      old.toKm != toKm ||
      !identical(old.samples, samples);
}
