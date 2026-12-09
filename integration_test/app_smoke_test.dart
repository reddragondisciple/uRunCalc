import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('logs in, switches modes and opens diagnostics', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app_mode_v1': 'ultra',
    });
    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();

    expect(find.text('Ultra'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('mode-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simple').last);
    await tester.pumpAndSettle();
    expect(find.text('Simple'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('mode-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Info').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('info-diagnostics')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.diagnosticsTitle), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('diagnostics-close')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.diagnosticsTitle), findsNothing);
  });

  testWidgets('settings menu opens the backup dialog', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app_mode_v1': 'ultra',
    });
    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pace-settings-button')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.paceSettingsTitle), findsOneWidget);

    final backup = find.byKey(const ValueKey('pace-settings-backup'));
    await tester.ensureVisible(backup);
    await tester.tap(backup);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.backupTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('backup-export')), findsOneWidget);
    expect(find.byKey(const ValueKey('backup-import')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('backup-close')));
    await tester.pumpAndSettle();
  });
}
