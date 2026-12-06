import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/weather_wind_style.dart';

void main() {
  test('цвет ветра: обычный, зелёный, жёлтый, красный', () {
    expect(windSpeedColor(8.9 * 3.6), isNull);
    expect(windSpeedColor(9 * 3.6), const Color(0xFF69F0AE));
    expect(windSpeedColor(14.9 * 3.6), const Color(0xFF69F0AE));
    expect(windSpeedColor(15 * 3.6), const Color(0xFFFFD54F));
    expect(windSpeedColor(20 * 3.6), const Color(0xFFFFD54F));
    expect(windSpeedColor(20.1 * 3.6), const Color(0xFFFF5252));
  });
}
