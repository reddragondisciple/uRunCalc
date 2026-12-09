import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/info/info_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('показывает название, автора и ссылку', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: InfoView())),
    );

    expect(find.text(AppStrings.appName), findsOneWidget);
    expect(find.text(AppStrings.infoTagline), findsOneWidget);
    expect(find.text(AppStrings.infoAuthor), findsOneWidget);
    expect(find.byKey(const ValueKey('info-github-link')), findsOneWidget);
    expect(find.text(AppStrings.infoCopyHint), findsOneWidget);
    expect(find.byKey(const ValueKey('info-diagnostics')), findsOneWidget);
  });

  testWidgets('тап по ссылке копирует её и показывает сообщение', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: InfoView())),
    );
    await tester.tap(find.byKey(const ValueKey('info-github-link')));
    await tester.pumpAndSettle();

    final copy = calls.where((call) => call.method == 'Clipboard.setData');
    expect(copy, hasLength(1));
    expect(
      (copy.single.arguments as Map<Object?, Object?>)['text'],
      'https://github.com/reddragondisciple/uRunCalc',
    );
    expect(find.text(AppStrings.infoLinkCopied), findsOneWidget);
  });
}
