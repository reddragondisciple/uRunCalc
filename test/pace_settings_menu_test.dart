import 'package:material_ui/material_ui.dart';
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
  VoidCallback? onPersonalTracks,
  VoidCallback? onMap,
  VoidCallback? onRecalculatePlan,
  VoidCallback? onNutrition,
  VoidCallback? onLoadCheckpoints,
  VoidCallback? onLoadPlaces,
  VoidCallback? onColumns,
  VoidCallback? onImportGpx,
  VoidCallback? onTrackSlot,
  VoidCallback? onBackup,
  VoidCallback? onCache,
  VoidCallback? onTour,
  VoidCallback? onRaceLive,
  void Function(bool enabled)? onMountain,
}) {
  return PaceSettingsActions(
    onColumns: () async {
      onColumns?.call();
    },
    onRecalculatePlan: () async {
      onRecalculatePlan?.call();
    },
    onMountainChanged: (enabled) {
      onMountain?.call(enabled);
    },
    onImportGpx: () async {
      onImportGpx?.call();
    },
    onTrackSlot: () async {
      onTrackSlot?.call();
    },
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
    onPersonalTracks: () async {
      onPersonalTracks?.call();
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
    onBackup: onBackup == null
        ? null
        : () async {
            onBackup.call();
          },
    onCache: onCache == null
        ? null
        : () async {
            onCache.call();
          },
    onTour: onTour == null
        ? null
        : () async {
            onTour.call();
          },
    onRaceLive: onRaceLive == null
        ? null
        : () async {
            onRaceLive.call();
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

  testWidgets('race live item calls its action', (tester) async {
    var raceLive = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onRaceLive: () => raceLive = true),
    );

    expect(find.text(AppStrings.paceSettingsRaceLive), findsOneWidget);
    final item = find.byKey(const ValueKey('pace-settings-race-live'));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();

    expect(raceLive, isTrue);
  });

  testWidgets('race live item is disabled without a distance', (tester) async {
    var raceLive = false;
    await _pumpMenu(
      tester,
      state: const PaceSettingsState(
        mountainMode: false,
        activeSlotLabel: 'Основной',
        hasDistance: false,
      ),
      actions: _actions(onRaceLive: () => raceLive = true),
    );

    final item = find.byKey(const ValueKey('pace-settings-race-live'));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.paceSettingsRaceLive), findsOneWidget);
    expect(raceLive, isFalse);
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

  testWidgets('columns, recalculation and calibration call their actions', (
    tester,
  ) async {
    var columns = false;
    var recalculated = false;
    var calibration = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onColumns: () => columns = true,
        onRecalculatePlan: () => recalculated = true,
        onPersonalTracks: () => calibration = true,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('pace-settings-columns')));
    await tester.pumpAndSettle();
    expect(columns, isTrue);

    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onColumns: () => columns = true,
        onRecalculatePlan: () => recalculated = true,
        onPersonalTracks: () => calibration = true,
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('pace-settings-recalculate-plan')),
    );
    await tester.pumpAndSettle();
    expect(recalculated, isTrue);

    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onColumns: () => columns = true,
        onRecalculatePlan: () => recalculated = true,
        onPersonalTracks: () => calibration = true,
      ),
    );
    final calibrationItem = find.byKey(
      const ValueKey('pace-settings-personal-tracks'),
    );
    await tester.ensureVisible(calibrationItem);
    await tester.tap(calibrationItem);
    await tester.pumpAndSettle();
    expect(calibration, isTrue);
  });

  testWidgets('mountain item reports the new state', (tester) async {
    final changes = <bool>[];
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onMountain: changes.add),
    );
    await tester.tap(find.byKey(const ValueKey('pace-settings-mountain')));
    await tester.pumpAndSettle();
    expect(changes, [true]);

    await _pumpMenu(
      tester,
      state: const PaceSettingsState(
        mountainMode: true,
        activeSlotLabel: 'Основной',
      ),
      actions: _actions(onMountain: changes.add),
    );
    await tester.tap(find.byKey(const ValueKey('pace-settings-mountain')));
    await tester.pumpAndSettle();
    expect(changes, [true, false]);
  });

  testWidgets('GPX import and track slot call their actions', (tester) async {
    var imported = false;
    var slot = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onImportGpx: () => imported = true,
        onTrackSlot: () => slot = true,
      ),
    );
    final importItem = find.byKey(const ValueKey('pace-settings-import-gpx'));
    await tester.ensureVisible(importItem);
    await tester.tap(importItem);
    await tester.pumpAndSettle();
    expect(imported, isTrue);

    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onImportGpx: () => imported = true,
        onTrackSlot: () => slot = true,
      ),
    );
    final slotItem = find.byKey(const ValueKey('pace-settings-track-slot'));
    await tester.ensureVisible(slotItem);
    await tester.tap(slotItem);
    await tester.pumpAndSettle();
    expect(slot, isTrue);
  });

  testWidgets('backup opens from the gear menu', (tester) async {
    var opened = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onBackup: () => opened = true),
    );

    final backupItem = find.byKey(const ValueKey('pace-settings-backup'));
    await tester.ensureVisible(backupItem);
    await tester.tap(backupItem);
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  });

  testWidgets('cache settings open from the gear menu', (tester) async {
    var opened = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onCache: () => opened = true),
    );

    final cacheItem = find.byKey(const ValueKey('pace-settings-cache'));
    await tester.ensureVisible(cacheItem);
    await tester.tap(cacheItem);
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  });

  testWidgets('training tour starts from the gear menu', (tester) async {
    var started = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(onTour: () => started = true),
    );

    final tourItem = find.byKey(const ValueKey('pace-settings-tour'));
    await tester.ensureVisible(tourItem);
    await tester.tap(tourItem);
    await tester.pumpAndSettle();
    expect(started, isTrue);
  });

  testWidgets('back closes the menu without running an action', (tester) async {
    var called = false;
    await _pumpMenu(
      tester,
      state: state,
      actions: _actions(
        onColumns: () => called = true,
        onRecalculatePlan: () => called = true,
        onImportGpx: () => called = true,
        onTrackSlot: () => called = true,
      ),
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.paceSettingsTitle), findsNothing);
    expect(called, isFalse);
  });
}
