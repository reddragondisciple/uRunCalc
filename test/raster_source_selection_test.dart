import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/track_store.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/environment_service.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';
import 'package:ultra_run_calc/features/pace/raster_coverage.dart';
import 'package:ultra_run_calc/features/pace/raster_sources.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';
import 'package:ultra_run_calc/main.dart';

import 'elevation_row_widget_test.dart' show usePhoneSize;

class _EmptyOsm implements OsmProvider {
  const _EmptyOsm();

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async =>
      const OsmData();
}

class _UnusedWeather implements WeatherProvider {
  const _UnusedWeather();

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async => const WeatherFetchResult(
    samples: [],
    mode: WeatherMode.historical,
    hasWeatherBand: false,
  );
}

class _MemoryTrackStore implements TrackFileStore {
  _MemoryTrackStore(this.files);

  final Map<String, String> files;

  @override
  Future<String?> read({
    required String distanceKey,
    required String fileName,
  }) async => files['$distanceKey/$fileName'];

  @override
  Future<void> write({
    required String distanceKey,
    required String fileName,
    required String content,
  }) async => files['$distanceKey/$fileName'] = content;

  @override
  Future<void> deleteDistance(String distanceKey) async {
    files.removeWhere((key, _) => key.startsWith('$distanceKey/'));
  }

  @override
  Future<bool> exists({
    required String distanceKey,
    required String fileName,
  }) async => files.containsKey('$distanceKey/$fileName');
}

Map<String, dynamic> _trackMeta() => {
  'relativePath': 'primary.gpx',
  'originalName': 'hill.gpx',
  'importedAtMs': 1,
  'points': 6,
  'lengthM': 1500,
  'ascentM': 50,
  'descentM': 50,
  'hasElevation': true,
  'offsetM': 0,
};

Map<String, dynamic> _state() => {
  'events': [
    {
      'name': 'GRUT',
      'distances': [
        {'name': 'T100', 'checkpoints': 6},
        {'name': 'T50', 'checkpoints': 4},
      ],
    },
  ],
  'selectedEvent': 'GRUT',
  'selectedDistance': 'T100',
  'tables': {
    'GRUT': {
      'T100': {
        'columns': 6,
        'fitTable': true,
        'tableTimes': ['0800', '', '', '', '', ''],
        'tableDistances': ['0', '11', '18.8', '30', '70.2', '94'],
        'planTimes': List.filled(6, ''),
        'planPaces': List.filled(6, ''),
        'notes': List.filled(6, ''),
        'water': List.filled(6, ''),
        'food': List.filled(6, ''),
        'mountain': {
          'enabled': true,
          'tracks': {'active': 'primary', 'primary': _trackMeta()},
        },
        'environment': {'surfaceEnabled': true},
      },
    },
  },
};

Future<void> _openSurfaceDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('pace-settings-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('pace-settings-surface')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    debugParseTrackSynchronously = true;
    debugEnvironmentServiceOverride = EnvironmentService(
      osm: const _EmptyOsm(),
      weather: const _UnusedWeather(),
      raster: const NoopRasterCoverageProvider(),
    );
    SharedPreferences.setMockInitialValues({
      'app_mode_v1': 'simple',
      'ultra_state_v1': jsonEncode(_state()),
    });
    debugTrackFileStoreOverride = _MemoryTrackStore({
      '${trackDistanceKey('GRUT', 'T100')}/primary.gpx': File(
        'test/fixtures/hill.gpx',
      ).readAsStringSync(),
    });
  });

  tearDown(() {
    debugParseTrackSynchronously = false;
    debugTrackFileStoreOverride = null;
    debugEnvironmentServiceOverride = null;
  });

  Future<void> pumpApp(WidgetTester tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mode-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ultra').last);
    await tester.pumpAndSettle();
  }

  testWidgets('raster source is chosen per distance and kept in the dialog', (
    tester,
  ) async {
    await pumpApp(tester);
    await _openSurfaceDialog(tester);

    final ioTile = find.byKey(
      const ValueKey('environment-surface-source-io-lulc-2021'),
    );
    expect(ioTile, findsOneWidget);
    await tester.tap(ioTile);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('environment-surface-apply')));
    await tester.pumpAndSettle();

    await _openSurfaceDialog(tester);
    final selected = tester
        .widget<RadioGroup<SurfaceRasterSource>>(
          find.byType(RadioGroup<SurfaceRasterSource>),
        )
        .groupValue;
    expect(selected, SurfaceRasterSource.ioLulc2021);
  });

  testWidgets('comparison button opens the separate screen', (tester) async {
    await pumpApp(tester);
    await _openSurfaceDialog(tester);
    final compare = find.byKey(const ValueKey('environment-surface-compare'));
    await tester.ensureVisible(compare);
    await tester.pumpAndSettle();
    await tester.tap(compare);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.rasterComparisonTitle), findsOneWidget);
    expect(find.textContaining(AppStrings.rasterComparisonOsm), findsWidgets);
    expect(find.text(SurfaceRasterSource.worldCover2021.label), findsOneWidget);
    expect(find.text(SurfaceRasterSource.ioLulc2021.label), findsOneWidget);
  });

  testWidgets('Copernicus is selectable and joins comparison only then', (
    tester,
  ) async {
    await pumpApp(tester);
    await _openSurfaceDialog(tester);

    final option = find.byKey(
      const ValueKey('environment-surface-source-copernicus-lc100-2019'),
    );
    expect(option, findsOneWidget);
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('environment-surface-apply')));
    await tester.pumpAndSettle();

    await _openSurfaceDialog(tester);
    final selected = tester
        .widget<RadioGroup<SurfaceRasterSource>>(
          find.byType(RadioGroup<SurfaceRasterSource>),
        )
        .groupValue;
    expect(selected, SurfaceRasterSource.copernicusLc1002019);

    final compare = find.byKey(const ValueKey('environment-surface-compare'));
    await tester.ensureVisible(compare);
    await tester.pumpAndSettle();
    await tester.tap(compare);
    await tester.pumpAndSettle();

    expect(
      find.text(SurfaceRasterSource.copernicusLc1002019.label),
      findsOneWidget,
    );
  });
}
