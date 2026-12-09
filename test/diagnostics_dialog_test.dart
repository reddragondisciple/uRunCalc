import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/diagnostics/diagnostics_dialog.dart';

void main() {
  testWidgets('shows the report and opens a GitHub issue', (tester) async {
    Uri? opened;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const ValueKey('open-diagnostics'),
              onPressed: () => showDiagnosticsDialog(
                context,
                buildReport: () async => 'diagnostic body',
                launch: (uri) async {
                  opened = uri;
                  return true;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-diagnostics')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.diagnosticsTitle), findsOneWidget);
    final text = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(text.data, 'diagnostic body');

    await tester.tap(find.byKey(const ValueKey('diagnostics-issue')));
    await tester.pumpAndSettle();

    expect(opened?.queryParameters['body'], 'diagnostic body');
  });
}
