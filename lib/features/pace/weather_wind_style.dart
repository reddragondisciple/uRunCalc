/// Цветовая индикация скорости ветра.
///
/// Порог считается по м/с, хотя провайдеры отдают км/ч. Цвет применяется
/// только к части строки с ветром, а не ко всей погодной строке.
library;

import 'package:material_ui/material_ui.dart';

/// Цвет для скорости ветра. `null` — обычный цвет текста.
Color? windSpeedColor(double? kmh) {
  if (kmh == null) return null;
  final ms = kmh / 3.6;
  if (ms > 20) return const Color(0xFFFF5252);
  if (ms >= 15) return const Color(0xFFFFD54F);
  if (ms >= 9) return const Color(0xFF69F0AE);
  return null;
}

/// Текст со стилем только для фрагмента `💨 …` до ближайшей запятой.
TextSpan windHighlightSpan(String text, double? kmh, TextStyle? style) {
  final color = windSpeedColor(kmh);
  if (color == null) return TextSpan(text: text, style: style);
  final children = <TextSpan>[];
  var cursor = 0;
  while (true) {
    final start = text.indexOf('💨', cursor);
    if (start < 0) break;
    var end = text.indexOf(',', start);
    if (end < 0) end = text.length;
    if (start > cursor) {
      children.add(TextSpan(text: text.substring(cursor, start)));
    }
    children.add(
      TextSpan(
        text: text.substring(start, end),
        style: style?.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
    cursor = end;
  }
  if (children.isEmpty) return TextSpan(text: text, style: style);
  if (cursor < text.length) {
    children.add(TextSpan(text: text.substring(cursor)));
  }
  return TextSpan(style: style, children: children);
}
