import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/cache/cache_dialog.dart';
import 'package:ultra_run_calc/features/cache/cache_storage_base.dart';

class _FakeStorage implements CacheStorage {
  _FakeStorage({this.supported = true});

  final bool supported;
  CacheUsage usage = const CacheUsage(
    mapBytes: 3 * 1024 * 1024,
    mapFiles: 42,
    environmentBytes: 70 * 1024,
    environmentFiles: 3,
  );
  int clearedMap = 0;
  int clearedEnvironment = 0;

  @override
  bool get isSupported => supported;

  @override
  Future<CacheUsage> readUsage() async => usage;

  @override
  Future<int> clearMapTiles() async {
    clearedMap++;
    final freed = usage.mapBytes;
    usage = CacheUsage(
      mapBytes: 0,
      mapFiles: 0,
      environmentBytes: usage.environmentBytes,
      environmentFiles: usage.environmentFiles,
    );
    return freed;
  }

  @override
  Future<int> clearEnvironment() async {
    clearedEnvironment++;
    final freed = usage.environmentBytes;
    usage = CacheUsage(
      mapBytes: usage.mapBytes,
      mapFiles: usage.mapFiles,
      environmentBytes: 0,
      environmentFiles: 0,
    );
    return freed;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpDialog(
    WidgetTester tester, {
    required CacheStorage storage,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const ValueKey('open-cache'),
              onPressed: () =>
                  showCacheDialog(context, openStorage: () async => storage),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-cache')));
    await tester.pumpAndSettle();
  }

  testWidgets('shows both caches with sizes and limits', (tester) async {
    await pumpDialog(tester, storage: _FakeStorage());

    expect(find.text(AppStrings.cacheTitle), findsOneWidget);
    expect(find.text(AppStrings.cacheMapTitle), findsOneWidget);
    expect(find.text(AppStrings.cacheEnvironmentTitle), findsOneWidget);
    expect(
      find.textContaining(formatCacheBytes(3 * 1024 * 1024)),
      findsOneWidget,
    );
    expect(find.textContaining(formatCacheBytes(70 * 1024)), findsOneWidget);
    expect(find.textContaining('из 250 МБ'), findsOneWidget);
    expect(find.textContaining('файлов: 42'), findsOneWidget);
    expect(find.text(AppStrings.cacheMapKeepsRegion), findsOneWidget);
  });

  testWidgets('clearing map tiles updates usage and reports freed space', (
    tester,
  ) async {
    final storage = _FakeStorage();
    await pumpDialog(tester, storage: storage);

    await tester.tap(find.byKey(const ValueKey('cache-clear-map')));
    await tester.pumpAndSettle();

    expect(storage.clearedMap, 1);
    expect(storage.clearedEnvironment, 0);
    expect(
      find.text(AppStrings.cacheFreed(formatCacheBytes(3 * 1024 * 1024))),
      findsOneWidget,
    );
    expect(find.textContaining('файлов: 0'), findsOneWidget);
  });

  testWidgets('clearing the environment cache calls its own storage', (
    tester,
  ) async {
    final storage = _FakeStorage();
    await pumpDialog(tester, storage: storage);

    await tester.tap(find.byKey(const ValueKey('cache-clear-environment')));
    await tester.pumpAndSettle();

    expect(storage.clearedMap, 0);
    expect(storage.clearedEnvironment, 1);
    expect(
      find.text(AppStrings.cacheFreed(formatCacheBytes(70 * 1024))),
      findsOneWidget,
    );
  });

  testWidgets('web-like storage explains the limitation', (tester) async {
    await pumpDialog(tester, storage: _FakeStorage(supported: false));

    expect(find.text(AppStrings.cacheUnsupported), findsOneWidget);
    expect(find.byKey(const ValueKey('cache-clear-map')), findsNothing);
  });
}
