/// Холст экрана итогов: фон, выбранные показатели и подпись карты.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/app_strings.dart';
import '../../../theme/app_colors.dart';
import 'poster_data.dart';
import 'poster_options.dart';

class PosterCanvas extends StatelessWidget {
  const PosterCanvas({
    super.key,
    required this.data,
    required this.selectedFields,
    required this.style,
    required this.background,
    this.attribution = '',
  });

  final PosterData data;
  final Set<PosterField> selectedFields;
  final PosterStyle style;
  final Widget background;

  /// Подпись источника карты. Пустая строка — карты без подписей нет.
  final String attribution;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final unit = (math.min(size.width, size.height) / 360).clamp(
            0.45,
            3.0,
          );
          final attr = attribution.trim();
          final attributionReserve = attr.isEmpty ? 0.0 : 17 * unit;
          return Stack(
            fit: StackFit.expand,
            children: [
              background,
              IgnorePointer(
                child: _PosterOverlay(
                  data: data,
                  selectedFields: selectedFields,
                  style: style,
                  unit: unit,
                  canvasSize: size,
                  attributionReserve: attributionReserve,
                ),
              ),
              if (attr.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: _PosterAttribution(
                      text: attr,
                      unit: unit,
                      canvasSize: size,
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

class _PosterOverlay extends StatelessWidget {
  const _PosterOverlay({
    required this.data,
    required this.selectedFields,
    required this.style,
    required this.unit,
    required this.canvasSize,
    required this.attributionReserve,
  });

  final PosterData data;
  final Set<PosterField> selectedFields;
  final PosterStyle style;
  final double unit;
  final Size canvasSize;
  final double attributionReserve;

  @override
  Widget build(BuildContext context) {
    final bib = selectedFields.contains(PosterField.bib)
        ? posterFieldValue(PosterField.bib, data)
        : null;
    final status = selectedFields.contains(PosterField.status)
        ? posterFieldValue(PosterField.status, data)
        : null;
    final selectedAvailable = posterAvailableFields(data, selectedFields);
    PosterField? hero;
    for (final field in selectedAvailable) {
      if (field == PosterField.bib || field == PosterField.status) continue;
      hero = field;
      break;
    }
    final blocks = <({PosterBlock block, List<PosterField> fields})>[];
    for (final entry in posterAvailableBlocks(data)) {
      final fields = [
        for (final field in entry.fields)
          if (selectedFields.contains(field) && field != hero) field,
      ];
      if (fields.isNotEmpty) {
        blocks.add((block: entry.block, fields: fields));
      }
    }
    final padH = canvasSize.width * 0.06;
    final padV = canvasSize.height * 0.045;
    final bottom = padV + attributionReserve;

    if (style == PosterStyle.edges) {
      return _buildEdges(
        padH: padH,
        padV: padV,
        bottom: bottom,
        hero: hero,
        blocks: blocks,
        bib: bib,
        status: status,
      );
    }

    final isTop = style == PosterStyle.top;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _PosterHeader(
          data: data,
          bib: bib,
          status: status,
          unit: unit,
          shadows: _shadows(unit),
        ),
        if (hero != null) ...[
          SizedBox(height: 12 * unit),
          _PosterHero(field: hero, data: data, unit: unit),
        ],
        for (final entry in blocks) ...[
          SizedBox(height: 10 * unit),
          _PosterBlockView(
            block: entry.block,
            fields: entry.fields,
            data: data,
            unit: unit,
          ),
        ],
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: isTop ? 0 : null,
          bottom: isTop ? null : 0,
          height: canvasSize.height * 0.58,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: isTop ? Alignment.topCenter : Alignment.bottomCenter,
                  end: isTop ? Alignment.bottomCenter : Alignment.topCenter,
                  colors: const [
                    Color(0xE6000000),
                    Color(0x8C000000),
                    Color(0x00000000),
                  ],
                  stops: const [0, 0.56, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: padH,
          right: padH,
          top: isTop ? padV : null,
          bottom: isTop ? null : bottom,
          child: KeyedSubtree(
            key: ValueKey('poster-overlay-${style.name}'),
            child: content,
          ),
        ),
      ],
    );
  }

  Widget _buildEdges({
    required double padH,
    required double padV,
    required double bottom,
    required PosterField? hero,
    required List<({PosterBlock block, List<PosterField> fields})> blocks,
    required String? bib,
    required String? status,
  }) {
    const placeFields = {
      PosterField.placeOverall,
      PosterField.placeGender,
      PosterField.placeCategory,
    };
    final bottomBlocks = <({PosterBlock block, List<PosterField> fields})>[];
    final topBlocks = <({PosterBlock block, List<PosterField> fields})>[];
    for (final entry in blocks) {
      final isPlaces = entry.block.fields.any(placeFields.contains);
      if (isPlaces) {
        bottomBlocks.add(entry);
      } else {
        topBlocks.add(entry);
      }
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: canvasSize.height * 0.38,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xD9000000),
                    Color(0x66000000),
                    Color(0x00000000),
                  ],
                  stops: [0, 0.5, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: canvasSize.height * 0.42,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Color(0xE6000000),
                    Color(0x73000000),
                    Color(0x00000000),
                  ],
                  stops: [0, 0.48, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: padH,
          right: padH,
          top: padV,
          child: KeyedSubtree(
            key: const ValueKey('poster-overlay-edges-top'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _PosterHeader(
                  data: data,
                  bib: bib,
                  status: status,
                  unit: unit,
                  shadows: _shadows(unit),
                ),
                for (final entry in topBlocks) ...[
                  SizedBox(height: 8 * unit),
                  _PosterBlockView(
                    block: entry.block,
                    fields: entry.fields,
                    data: data,
                    unit: unit,
                  ),
                ],
              ],
            ),
          ),
        ),
        Positioned(
          left: padH,
          right: padH,
          bottom: bottom,
          child: KeyedSubtree(
            key: const ValueKey('poster-overlay-edges-bottom'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hero != null)
                  _PosterHero(field: hero, data: data, unit: unit),
                for (final entry in bottomBlocks) ...[
                  if (hero != null) SizedBox(height: 8 * unit),
                  _PosterBlockView(
                    block: entry.block,
                    fields: entry.fields,
                    data: data,
                    unit: unit,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PosterHeader extends StatelessWidget {
  const _PosterHeader({
    required this.data,
    required this.bib,
    required this.status,
    required this.unit,
    required this.shadows,
  });

  final PosterData data;
  final String? bib;
  final String? status;
  final double unit;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) {
    final pillParts = [
      if (bib != null) AppStrings.raceLivePosterBib(bib!),
      ?status,
    ];
    final pillText = pillParts.join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                data.eventName,
                key: const ValueKey('poster-event-name'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.2 * unit,
                  height: 1.16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  shadows: shadows,
                ),
              ),
              SizedBox(height: 2 * unit),
              Text(
                data.distanceName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5 * unit,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3 * unit,
                  color: Colors.white70,
                  shadows: shadows,
                ),
              ),
            ],
          ),
        ),
        if (pillText.isNotEmpty) ...[
          SizedBox(width: 10 * unit),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: 8 * unit,
              vertical: 4 * unit,
            ),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(5 * unit),
              border: Border.all(color: Colors.white24, width: 0.8 * unit),
            ),
            child: Text(
              pillText,
              key: bib != null ? const ValueKey('poster-bib') : null,
              style: TextStyle(
                fontSize: 11.5 * unit,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                shadows: shadows,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PosterHero extends StatelessWidget {
  const _PosterHero({
    required this.field,
    required this.data,
    required this.unit,
  });

  final PosterField field;
  final PosterData data;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final value = posterFieldValue(field, data) ?? '';
    final fontSize = switch (value.length) {
      <= 8 => 60.0,
      <= 12 => 44.0,
      _ => 34.0,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          posterFieldLabel(field),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5 * unit,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5 * unit,
            color: AppColors.result,
            shadows: _shadows(unit),
          ),
        ),
        SizedBox(height: 3 * unit),
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              key: ValueKey('poster-hero-${field.name}'),
              maxLines: 1,
              style: TextStyle(
                fontSize: fontSize * unit,
                height: 1.0,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                shadows: _shadows(unit),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PosterBlockView extends StatelessWidget {
  const _PosterBlockView({
    required this.block,
    required this.fields,
    required this.data,
    required this.unit,
  });

  final PosterBlock block;
  final List<PosterField> fields;
  final PosterData data;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final shadows = _shadows(unit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          block.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.0 * unit,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6 * unit,
            color: AppColors.accent,
            shadows: shadows,
          ),
        ),
        SizedBox(height: 3 * unit),
        if (block.column)
          for (var i = 0; i < fields.length; i++) ...[
            if (i > 0) SizedBox(height: 2 * unit),
            _columnLine(fields[i], shadows),
          ]
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < fields.length; i++) ...[
                if (i > 0) SizedBox(width: 9 * unit),
                Expanded(child: _metricCell(fields[i], shadows)),
              ],
            ],
          ),
      ],
    );
  }

  Widget _metricCell(PosterField field, List<Shadow> shadows) {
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
              fontSize: 11.0 * unit,
              height: 1.1,
              color: Colors.white70,
              shadows: shadows,
            ),
          ),
        ),
        SizedBox(height: 2 * unit),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            posterFieldValue(field, data) ?? '',
            key: ValueKey('poster-value-${field.name}'),
            maxLines: 1,
            style: TextStyle(
              fontSize: 15.8 * unit,
              height: 1.12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              shadows: shadows,
            ),
          ),
        ),
      ],
    );
  }

  Widget _columnLine(PosterField field, List<Shadow> shadows) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            posterFieldLabel(field),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.0 * unit,
              height: 1.12,
              color: Colors.white70,
              shadows: shadows,
            ),
          ),
        ),
        SizedBox(width: 8 * unit),
        Text(
          posterFieldValue(field, data) ?? '',
          key: ValueKey('poster-value-${field.name}'),
          maxLines: 1,
          style: TextStyle(
            fontSize: 15.2 * unit,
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

class _PosterAttribution extends StatelessWidget {
  const _PosterAttribution({
    required this.text,
    required this.unit,
    required this.canvasSize,
  });

  final String text;
  final double unit;
  final Size canvasSize;

  @override
  Widget build(BuildContext context) {
    final padH = canvasSize.width * 0.06;
    final padV = canvasSize.height * 0.045;
    return Padding(
      padding: EdgeInsets.fromLTRB(padH, 0, padH, padV * 0.2),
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
                text,
                key: const ValueKey('poster-attribution'),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 8.5 * unit,
                  height: 1.1,
                  color: Colors.white70,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

List<Shadow> _shadows(double unit) => [
  Shadow(
    color: Colors.black.withValues(alpha: 0.65),
    blurRadius: 5 * unit,
    offset: Offset(0, 1 * unit),
  ),
];
