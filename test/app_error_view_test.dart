import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ultra_run_calc/core/app_reload.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/widgets/app_error_view.dart';

void main() {
  setUp(() {
    AppReload.instance.revision.value = 0;
  });

  testWidgets('shows a friendly message and restarts the interface', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppErrorView(
          details: FlutterErrorDetails(
            exception: StateError('boom'),
            stack: StackTrace.fromString('#0 widget'),
          ),
        ),
      ),
    );

    expect(find.text(AppStrings.errorViewTitle), findsOneWidget);
    expect(find.text(AppStrings.errorViewBody), findsOneWidget);
    expect(find.byKey(const ValueKey('error-copy')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('error-restart')));
    await tester.pump();

    expect(AppReload.instance.revision.value, 1);
  });
}
