import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/weather_wind_style.dart';

void main() {
  test('цвет ветра: обычный, зелёный, жёлтый, красный', () {
    expect(windSpeedColor(null), isNull);
    expect(windSpeedColor(8.9 * 3.6), isNull);
    expect(windSpeedColor(9 * 3.6), const Color(0xFF69F0AE));
    expect(windSpeedColor(14.9 * 3.6), const Color(0xFF69F0AE));
    expect(windSpeedColor(15 * 3.6), const Color(0xFFFFD54F));
    expect(windSpeedColor(20 * 3.6), const Color(0xFFFFD54F));
    expect(windSpeedColor(20.1 * 3.6), const Color(0xFFFF5252));
  });

  test('without a wind colour the whole text stays unstyled', () {
    const style = TextStyle(fontSize: 12);
    final span = windHighlightSpan('Ветер: 💨 5 км/ч, ясно', 5 * 3.6, style);

    expect(span.text, 'Ветер: 💨 5 км/ч, ясно');
    expect(span.style, style);
    expect(span.children, isNull);
  });

  test('text without a wind icon is returned as one span', () {
    const style = TextStyle(fontSize: 12);
    final span = windHighlightSpan('Ветер 20 км/ч', 20 * 3.6, style);

    expect(span.text, 'Ветер 20 км/ч');
    expect(span.children, isNull);
  });

  test('only the wind fragment up to the comma is coloured', () {
    final span = windHighlightSpan(
      'Ветер: 💨 20 км/ч, дождь',
      20 * 3.6,
      const TextStyle(fontSize: 12),
    );

    final parts = span.children!.cast<TextSpan>();
    expect(parts, hasLength(3));
    expect(parts[1].text, '💨 20 км/ч');
    expect(parts[1].style?.color, const Color(0xFFFFD54F));
    expect(parts[1].style?.fontWeight, FontWeight.w600);
    expect(parts[2].text, ', дождь');
  });

  test('wind at the end of the line is coloured to the end', () {
    final span = windHighlightSpan(
      'Ветер: 💨 25 км/ч',
      25 * 3.6,
      const TextStyle(fontSize: 12),
    );

    final parts = span.children!.cast<TextSpan>();
    expect(parts.last.text, '💨 25 км/ч');
    expect(parts.last.style?.color, const Color(0xFFFF5252));
  });
}
