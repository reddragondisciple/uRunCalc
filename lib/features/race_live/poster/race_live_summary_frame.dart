/// Первый полноэкранный кадр «Итогов гонки» в стиле «тёмная вуаль»:
/// приглушённая карта с треком на фоне, данные поверх неё без карточек.
/// Смысловые блоки не разрываются: поля блока стоят одной строкой или
/// одной колонкой.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/app_strings.dart';
import '../../../theme/app_colors.dart';
import 'poster_data.dart';

class RaceLiveSummaryFrame extends StatelessWidget {
  const RaceLiveSummaryFrame({
    super.key,
    required this.data,
    required this.background,
    required this.safeInsets,
    this.attribution = '',
    this.updatedText,
    this.errorText,
  });

  final PosterData data;

  /// Фон на весь кадр: карта трека или запасной градиент.
  final Widget background;

  /// Место под системные панели и шапку экрана. Контент кадра начинается
  /// ниже [safeInsets.top] и заканчивается выше [safeInsets.bottom].
  final EdgeInsets safeInsets;

  /// Подпись источника карты; пустая строка — карты без подписей нет.
  final String attribution;
  final String? updatedText;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final unit = math
              .min(size.width / 390, size.height / 780)
              .clamp(0.78, 1.5);
          final padH = size.width * 0.048;
          final attrReserve = attribution.trim().isEmpty ? 0.0 : 17 * unit;
          final metaHeight =
              (updatedText != null ? 19 * unit : 0.0) +
              (errorText != null ? 24 * unit : 0.0) +
              ((updatedText != null || errorText != null) ? 4 * unit : 0.0);
          final contentTop = safeInsets.top + metaHeight;
          final contentBottom = safeInsets.bottom + attrReserve;
          return Stack(
            fit: StackFit.expand,
            children: [
              background,
              // Тёмная вуаль: карта и трек остаются видны, но не спорят
              // с текстом; к низу затемнение усиливается.
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x4D000000),
                        Color(0x73000000),
                        Color(0xA6000000),
                        Color(0xC7000000),
                      ],
                      stops: [0, 0.30, 0.62, 1],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: padH,
                right: padH,
                top: contentTop,
                bottom: contentBottom,
                child: _SummaryContent(data: data, unit: unit),
              ),
              if (updatedText != null || errorText != null)
                Positioned(
                  left: padH,
                  right: padH,
                  top: safeInsets.top,
                  child: IgnorePointer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (updatedText != null)
                          Text(
                            updatedText!,
                            key: const ValueKey('race-result-updated'),
                            style: TextStyle(
                              fontSize: 12 * unit,
                              color: Colors.white60,
                              shadows: _shadows(unit),
                            ),
                          ),
                        if (errorText != null) ...[
                          if (updatedText != null) SizedBox(height: 2 * unit),
                          Text(
                            errorText!,
                            key: const ValueKey('race-result-error'),
                            style: TextStyle(
                              fontSize: 13 * unit,
                              fontWeight: FontWeight.w600,
                              color: AppColors.danger,
                              shadows: _shadows(unit),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (attribution.trim().isNotEmpty)
                Positioned(
                  left: padH,
                  right: padH,
                  bottom: safeInsets.bottom,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomRight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(3 * unit),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4 * unit,
                              vertical: 2 * unit,
                            ),
                            child: Text(
                              attribution,
                              key: const ValueKey('race-summary-attribution'),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 9.5 * unit,
                                height: 1.1,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryContent extends StatelessWidget {
  const _SummaryContent({required this.data, required this.unit});

  final PosterData data;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final bib = posterFieldValue(PosterField.bib, data);
    final status = posterFieldValue(PosterField.status, data);
    final statusText = [
      if (bib != null && bib.trim().isNotEmpty) bib.trim(),
      if (status != null && status.trim().isNotEmpty) status.trim(),
    ].join(' · ');
    final chip = posterFieldValue(PosterField.chipTime, data);
    final gun = posterFieldValue(PosterField.gunTime, data);
    final hasBothTimes = chip != null && gun != null;
    final blocks = posterAvailableBlocks(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                '${data.eventName} · ${data.distanceName}',
                key: const ValueKey('race-result-title'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17 * unit,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  shadows: _shadows(unit),
                ),
              ),
            ),
            if (statusText.isNotEmpty) ...[
              SizedBox(width: 10 * unit),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 9 * unit,
                  vertical: 4.5 * unit,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(7 * unit),
                  border: Border.all(color: Colors.white24, width: 0.8 * unit),
                ),
                child: Text(
                  statusText,
                  key: const ValueKey('race-result-status'),
                  style: TextStyle(
                    fontSize: 13 * unit,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    shadows: _shadows(unit),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (chip != null || gun != null) ...[
          SizedBox(height: 9 * unit),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (chip != null)
                Expanded(
                  flex: hasBothTimes ? 3 : 1,
                  child: _HeroMetric(
                    label: AppStrings.raceLiveChipTime,
                    value: chip,
                    valueKey: const ValueKey('race-result-chip'),
                    fontSize: 54 * unit,
                    unit: unit,
                  ),
                ),
              if (hasBothTimes) SizedBox(width: 14 * unit),
              if (gun != null)
                Expanded(
                  flex: hasBothTimes ? 2 : 1,
                  child: _HeroMetric(
                    label: AppStrings.raceLiveGunTime,
                    value: gun,
                    valueKey: const ValueKey('race-result-gun'),
                    fontSize: (hasBothTimes ? 28 : 54) * unit,
                    unit: unit,
                    alignRight: hasBothTimes,
                  ),
                ),
            ],
          ),
        ],
        SizedBox(height: 8 * unit),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final baseHeight = _blocksBaseHeight(blocks);
              final fit = baseHeight <= 0
                  ? 1.0
                  : (box.maxHeight / (baseHeight * unit * 1.05)).clamp(
                      0.55,
                      1.0,
                    );
              final scale = unit * fit;
              return Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < blocks.length; i++)
                    _SummaryBlock(
                      block: blocks[i].block,
                      fields: blocks[i].fields,
                      data: data,
                      scale: scale,
                      first: i == 0,
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

double _blocksBaseHeight(
  List<({PosterBlock block, List<PosterField> fields})> blocks,
) {
  var height = 0.0;
  for (var i = 0; i < blocks.length; i++) {
    final entry = blocks[i];
    if (i > 0) height += _dividerHeight;
    height += _captionHeight + _captionGap;
    if (entry.block.column) {
      for (var j = 0; j < entry.fields.length; j++) {
        if (j > 0) height += _columnRowGap;
        height += math.max(_labelHeight * 1.15, _columnValueHeight * 1.1);
      }
    } else {
      height += _labelHeight * 1.1 + _itemGap + _valueHeight * 1.1;
    }
  }
  return height;
}

const double _dividerHeight = 3.0 + 0.8;
const double _captionHeight = 11.0;
const double _captionGap = 3.5;
const double _labelHeight = 12.0;
const double _valueHeight = 17.0;
const double _columnValueHeight = 16.5;
const double _itemGap = 1.5;
const double _columnRowGap = 2.0;

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.label,
    required this.value,
    required this.valueKey,
    required this.fontSize,
    required this.unit,
    this.alignRight = false,
  });

  final String label;
  final String value;
  final Key valueKey;
  final double fontSize;
  final double unit;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: alignRight
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12 * unit,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3 * unit,
            color: AppColors.result,
            shadows: _shadows(unit),
          ),
        ),
        SizedBox(height: 2 * unit),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            value,
            key: valueKey,
            maxLines: 1,
            style: TextStyle(
              fontSize: fontSize,
              height: 1.0,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              shadows: _shadows(unit),
            ),
          ),
        ),
      ],
    );
  }
}

class _SummaryBlock extends StatelessWidget {
  const _SummaryBlock({
    required this.block,
    required this.fields,
    required this.data,
    required this.scale,
    required this.first,
  });

  final PosterBlock block;
  final List<PosterField> fields;
  final PosterData data;
  final double scale;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final shadows = _shadows(scale);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          block.title,
          style: TextStyle(
            fontSize: 11.0 * scale,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7 * scale,
            color: AppColors.accent,
            shadows: shadows,
          ),
        ),
        SizedBox(height: 3.5 * scale),
        if (block.column)
          for (var i = 0; i < fields.length; i++) ...[
            if (i > 0) SizedBox(height: 2 * scale),
            _columnRow(fields[i], shadows),
          ]
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < fields.length; i++) ...[
                if (i > 0) SizedBox(width: 9 * scale),
                Expanded(child: _rowCell(fields[i], shadows)),
              ],
            ],
          ),
      ],
    );
    if (first) return content;
    return Container(
      padding: EdgeInsets.only(top: 3 * scale),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.14),
            width: 0.8 * scale,
          ),
        ),
      ),
      child: content,
    );
  }

  Widget _rowCell(PosterField field, List<Shadow> shadows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            posterFieldLabel(field),
            maxLines: 1,
            style: TextStyle(
              fontSize: 12.0 * scale,
              height: 1.1,
              color: Colors.white70,
              shadows: shadows,
            ),
          ),
        ),
        SizedBox(height: 1.5 * scale),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            posterFieldValue(field, data) ?? '',
            key: _SummaryKeys.of(field),
            maxLines: 1,
            style: TextStyle(
              fontSize: 17.0 * scale,
              height: 1.1,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              shadows: shadows,
            ),
          ),
        ),
      ],
    );
  }

  Widget _columnRow(PosterField field, List<Shadow> shadows) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            posterFieldLabel(field),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.0 * scale,
              height: 1.15,
              color: Colors.white70,
              shadows: shadows,
            ),
          ),
        ),
        SizedBox(width: 8 * scale),
        Text(
          posterFieldValue(field, data) ?? '',
          key: _SummaryKeys.of(field),
          maxLines: 1,
          style: TextStyle(
            fontSize: 16.5 * scale,
            height: 1.1,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            shadows: shadows,
          ),
        ),
      ],
    );
  }
}

class _SummaryKeys {
  static Key? of(PosterField field) => switch (field) {
    PosterField.started => const ValueKey('race-result-started'),
    PosterField.finished => const ValueKey('race-result-finished'),
    PosterField.dnf => const ValueKey('race-result-dnf'),
    PosterField.dsq => const ValueKey('race-result-dsq'),
    _ => null,
  };
}

List<Shadow> _shadows(double unit) => [
  Shadow(
    color: Colors.black.withValues(alpha: 0.7),
    blurRadius: 5 * unit,
    offset: Offset(0, 1 * unit),
  ),
];
