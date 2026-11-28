import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/pace/pace_settings_menu.dart';

Future<void> _pumpMenu(
  WidgetTester tester, {
  required PaceSettingsState state,
  required PaceSettingsActions actions,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey('open-menu'),
              onPressed: () => PaceSettingsMenu.show(
                context,
                state: state,
                actions: actions,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-menu')));
  await tester.pumpAndSettle();
}

PaceSettingsActions _actions({
  VoidCallback? onSurface,
  VoidCallback? onWeather,
  VoidCallback? onShoes,
  VoidCallback? onFactors,
  VoidCallback? onCalibration,
  VoidCallback? onMap,
  VoidCallback? onRecalculatePlan,
  VoidCallback? onNutrition,
  VoidCallback? onLoadCheckpoints,
  VoidCallback? onLoadPlaces,
}) {
  return PaceSettingsActions(
    onColumns: () async {},
    onRecalculatePlan: () async {
      onRecalculatePlan?.call();
    },
    onMountainChanged: (_) {},
    onImportGpx: () async {},
    onTrackSlot: () async {},
    onMap: () async {
      onMap?.call();
    },
    onSurface: () async {
      onSurface?.call();
    },
    onWeather: () async {
      onWeather?.call();
    },
    onShoes: () async {
      onShoes?.call();
    },
    onFactors: () async {
      onFactors?.call();
    },
    onCalibration: () async {
      onCalibration?.call();
    },
    onNutrition: () async {
      onNutrition?.call();
    },
    onLoadCheckpoints: onLoadCheckpoints == null
        ? null
        : () async {
            onLoadCheckpoints.call();
          },
    onLoadPlaces: onLoadPlaces == null
        ? null
        : () async {
            onLoadPlaces.call();
          },
  );
}

void main() {
  const state = PaceSettingsState(
    mountainMode: false,
    activeSlotLabel: 'Основной',
  );

  testWidgets('shows the three environment checkboxes unchecked', (
    tester,
  ) async {
    await _pumpMenu(tester, state: state, actions: _actions());

    expect(find.text(AppStrings.paceSettingsSurface), findsOneWidget);
    expect(find.text(AppStrings.paceSettingsWeather), findsOneWidget);
    expect(find.text(AppStrings.paceSettingsShoes), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsWidgets);
    expect(find.byIcon(Icons.check_box), findsNothing);
  });

  testWidgets('checked state comes from the table settings', (tester) async {
    await _pumpMenu(
      tester,
      state: const PaceSettingsState(
        mountainMode: false,
        activeSlotLabel: 'Основной',
        surfaceEnabled: true,
        weatherEnabled: true,
        shoesEnabled: true,
      ),
      actions: _actions(),
    );

    expect(find.byIcon(Icons.check_box), findsNWidgets(3));
  });

  testWidgets('tapping a checkbox calls its dialog action', (tester) async {
    var surface = false;
    var weather = false;
    var shoes = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onSurface: () => surface = true,
        onWeather: () => weather = true,
        onShoes: () => shoes = true,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('pace-settings-surface')));
    await tester.pumpAndSettle();
    expect(surface, isTrue);

    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pace-settings-weather')));
    await tester.pumpAndSettle();
    expect(weather, isTrue);

    await tester.tap(find.byKey(const ValueKey('open-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pace-settings-shoes')));
    await tester.pumpAndSettle();
    expect(shoes, isTrue);
  });

  testWidgets('map item is disabled without a track', (tester) async {
    var opened = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onMap: () => opened = true),
    );

    expect(find.text(AppStrings.paceSettingsMap), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pace-settings-map')));
    await tester.pumpAndSettle();
    expect(opened, isFalse);
  });

  testWidgets('map item opens the map when a track is loaded', (tester) async {
    var opened = false;
    await _pumpMenu(
      tester,
      state: const PaceSettingsState(
        mountainMode: false,
        activeSlotLabel: 'Основной',
        hasTrack: true,
      ),
      actions: _actions(onMap: () => opened = true),
    );

    await tester.tap(find.byKey(const ValueKey('pace-settings-map')));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  });

  testWidgets('GPX import stays visible without mountain mode', (tester) async {
    await _pumpMenu(tester, state: state, actions: _actions());

    expect(find.text(AppStrings.paceSettingsMountain), findsOneWidget);
    expect(
      find.byKey(const ValueKey('pace-settings-import-gpx')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('pace-settings-track-slot')),
      findsOneWidget,
    );
  });

  testWidgets('coefficient editor opens from the gear menu', (tester) async {
    var factors = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onFactors: () => factors = true),
    );

    expect(find.text(AppStrings.paceSettingsFactors), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pace-settings-factors')));
    await tester.pumpAndSettle();

    expect(factors, isTrue);
  });

  testWidgets('nutrition item opens the nutrition dialog', (tester) async {
    var nutrition = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onNutrition: () => nutrition = true),
    );

    expect(find.text(AppStrings.paceSettingsNutrition), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pace-settings-nutrition')));
    await tester.pumpAndSettle();

    expect(nutrition, isTrue);
  });

  testWidgets('deferred stubs are removed from the gear menu', (tester) async {
    await _pumpMenu(tester, state: state, actions: _actions());

    expect(
      find.byKey(const ValueKey('pace-settings-stops-mode')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('pace-settings-export-tcx')),
      findsNothing,
    );
  });

  testWidgets('checkpoint and place GPX items call their actions', (
    tester,
  ) async {
    var checkpoints = false;
    var places = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onLoadCheckpoints: () => checkpoints = true,
        onLoadPlaces: () => places = true,
      ),
    );

    expect(find.text(AppStrings.paceSettingsLoadCheckpoints), findsOneWidget);
    expect(find.text(AppStrings.paceSettingsLoadPlaces), findsOneWidget);

    final checkpointItem = find.byKey(
      const ValueKey('pace-settings-load-checkpoints'),
    );
    await tester.ensureVisible(checkpointItem);
    await tester.tap(checkpointItem);
    await tester.pumpAndSettle();
    expect(checkpoints, isTrue);

    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onLoadCheckpoints: () => checkpoints = true,
        onLoadPlaces: () => places = true,
      ),
    );
    final placeItem = find.byKey(const ValueKey('pace-settings-load-places'));
    await tester.ensureVisible(placeItem);
    await tester.tap(placeItem);
    await tester.pumpAndSettle();
    expect(places, isTrue);
  });
}
