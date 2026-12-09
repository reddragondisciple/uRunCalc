import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/main.dart';

void main() {
  testWidgets('русская локаль: неделя в календаре начинается с понедельника', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app_mode_v1': 'simple'});
    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(Scaffold).first);
    final localizations = MaterialLocalizations.of(context);
    expect(localizations.firstDayOfWeekIndex, 1);
  });
}
