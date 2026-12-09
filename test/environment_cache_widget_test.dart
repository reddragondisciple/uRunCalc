import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/gpx/track_store.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/environment_service.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';
import 'package:ultra_run_calc/features/pace/start_time_zone_resolver.dart';
import 'package:ultra_run_calc/features/pace/race_time.dart';
import 'package:ultra_run_calc/features/pace/raster_coverage.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';
import 'package:ultra_run_calc/main.dart';

import 'elevation_row_widget_test.dart' show usePhoneSize;

class _CountingOsm implements OsmProvider {
  int calls = 0;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    calls++;
    return const OsmData();
  }
}

class _UnusedWeather implements WeatherProvider {
  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    throw StateError('погода не должна запрашиваться');
  }
}

class _FakeZoneResolver implements StartTimeZoneResolver {
  _FakeZoneResolver(this.info);

  final StartTimeZoneInfo? info;
  int calls = 0;

  @override
  Future<StartTimeZoneInfo?> resolve({
    required double lat,
    required double lon,
    required DateTime localDate,
  }) async {
    calls++;
    return info;
  }
}

class _CountingWeather implements WeatherProvider {
  int calls = 0;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    calls++;
    return const WeatherFetchResult(
      samples: [],
      mode: WeatherMode.historical,
      hasWeatherBand: false,
    );
  }
}

/// Запоминает времена запросов погоды: по ним видно, на какой план их
/// поставили.
class _RecordingWeather implements WeatherProvider {
  final List<WeatherQuery> queries = [];

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    this.queries.addAll(queries);
    return const WeatherFetchResult(
      samples: [],
      mode: WeatherMode.forecast,
      hasWeatherBand: true,
    );
  }
}

/// Растр даёт покрытие даже при пустом OSM — такого результата достаточно,
/// чтобы сохранить его в кэш.
class _GroundRaster implements RasterCoverageProvider {
  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    return RasterCoverageResult(
      candidates: List<RasterCandidate?>.filled(
        points.length,
        const RasterCandidate(
          type: SurfaceType.ground,
          weight: 0.40,
          source: 'worldcover',
        ),
      ),
    );
  }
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
  }) async {
    files['$distanceKey/$fileName'] = content;
  }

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

Map<String, dynamic> _state({Map<String, dynamic>? environment}) => {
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
        'environment': environment ?? {'surfaceEnabled': true},
      },
    },
  },
};

/// Таблица с заполненными лимитами на 49 часов и пустым планом.
///
/// Так выглядит новая дистанция с готовыми лимитами: именно на эти времена
/// должна запрашиваться погода, а не на плоский темп.
Map<String, dynamic> _limitState({
  required Map<String, dynamic> environment,
}) => {
  'events': [
    {
      'name': 'GRUT',
      'distances': [
        {'name': 'T100', 'checkpoints': 5},
      ],
    },
  ],
  'selectedEvent': 'GRUT',
  'selectedDistance': 'T100',
  'tables': {
    'GRUT': {
      'T100': {
        'columns': 7,
        'fitTable': true,
        'tableTimes': ['0800', '1700', '0100', '0900', '1700', '0100', '0900'],
        'tableDistances': [
          '0.00',
          '18.25',
          '36.5',
          '54.75',
          '73',
          '91.25',
          '109.5',
        ],
        'planTimes': List.filled(7, ''),
        'planPaces': List.filled(7, ''),
        'notes': List.filled(7, ''),
        'water': List.filled(7, ''),
        'food': List.filled(7, ''),
        'mountain': {
          'enabled': true,
          'tracks': {'active': 'primary', 'primary': _trackMeta()},
        },
        'environment': environment,
      },
    },
  },
};

String _cacheKey() =>
    '${trackDistanceKey('GRUT', 'T100')}/primary/primary.gpx/1'
    '|worldcover-2021@1|1:0:0:0:openMeteo:0:-';

/// Отпечаток времени прибытия для таблицы из [_state]: план пуст, лимиты
/// заполнены не полностью — значит, остаётся плоский темп 6:00/км.
const String _weatherArrivalKey = '0.00,11,18.8,30,70.2,94|flat:360';

EnvironmentData _cachedEnvironment() => const EnvironmentData(
  settings: EnvironmentSettings(surfaceEnabled: true),
  surface: [
    SurfaceRun(
      startM: 0,
      endM: 1500,
      type: SurfaceType.asphalt,
      wetness: Wetness.dry,
      confidence: 1,
      factor: 1,
    ),
  ],
  surfaceCoverage: 1,
);

String _cacheJson() => jsonEncode({
  'version': 1,
  'entries': {
    _cacheKey(): {'savedAtMs': 1, 'data': _cachedEnvironment().toJson()},
  },
});

Future<void> _pumpApp(
  WidgetTester tester, {
  Map<String, dynamic>? environment,
  Map<String, Object> extraPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues({
    'app_mode_v1': 'simple',
    'ultra_state_v1': jsonEncode(_state(environment: environment)),
    ...extraPrefs,
  });
  debugParseTrackSynchronously = true;
  debugTrackFileStoreOverride = _MemoryTrackStore({
    '${trackDistanceKey('GRUT', 'T100')}/primary.gpx': File(
      'test/fixtures/hill.gpx',
    ).readAsStringSync(),
  });
  await tester.pumpWidget(const CalculatorApp());
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('mode-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ultra').last);
  await tester.pumpAndSettle();
}

Future<void> _switchDistance(WidgetTester tester, String distance) async {
  await tester.tap(find.byKey(const ValueKey('pace-event-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('GRUT').last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(distance).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    debugParseTrackSynchronously = true;
  });

  tearDown(() {
    debugParseTrackSynchronously = false;
    debugTrackFileStoreOverride = null;
    debugEnvironmentServiceOverride = null;
  });

  testWidgets('сохранённое окружение восстанавливается без сети', (
    tester,
  ) async {
    final osm = _CountingOsm();
    debugEnvironmentServiceOverride = EnvironmentService(
      osm: osm,
      weather: _UnusedWeather(),
      raster: const NoopRasterCoverageProvider(),
    );
    usePhoneSize(tester);
    SharedPreferences.setMockInitialValues({
      'app_mode_v1': 'simple',
      'ultra_state_v1': jsonEncode(_state()),
      'environment_cache_v4': _cacheJson(),
    });

    debugTrackFileStoreOverride = _MemoryTrackStore({
      '${trackDistanceKey('GRUT', 'T100')}/primary.gpx': File(
        'test/fixtures/hill.gpx',
      ).readAsStringSync(),
    });
    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mode-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ultra').last);
    await tester.pumpAndSettle();

    expect(osm.calls, 0);
    expect(find.textContaining('Покрытие OSM: 100%'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('pace-refresh-environment')),
      findsOneWidget,
    );
  });

  testWidgets('переключение дистанции не повторяет сетевой запрос', (
    tester,
  ) async {
    final osm = _CountingOsm();
    debugEnvironmentServiceOverride = EnvironmentService(
      osm: osm,
      weather: _UnusedWeather(),
      raster: _GroundRaster(),
    );
    usePhoneSize(tester);
    await _pumpApp(tester);

    expect(osm.calls, 1);
    expect(
      find.byKey(const ValueKey('pace-refresh-environment')),
      findsOneWidget,
    );

    await _switchDistance(tester, 'T50');
    await _switchDistance(tester, 'T100');

    // Второй запрос не нужен: результат сохранён и восстановлен из кэша.
    expect(osm.calls, 1);
  });

  testWidgets('применение погоды не берёт старый кэш, если настройки прежние', (
    tester,
  ) async {
    final osm = _CountingOsm();
    debugEnvironmentServiceOverride = EnvironmentService(
      osm: osm,
      weather: _UnusedWeather(),
      raster: const NoopRasterCoverageProvider(),
    );
    usePhoneSize(tester);

    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day + 1, 5);
    final settings = EnvironmentSettings(
      surfaceEnabled: true,
      weatherEnabled: true,
      startUtc: start.toUtc(),
    );
    final cached = EnvironmentData(
      settings: settings,
      surface: _cachedEnvironment().surface,
      surfaceCoverage: 1,
    );
    final cacheKey =
        '${trackDistanceKey('GRUT', 'T100')}/primary/primary.gpx/1'
        '|worldcover-2021@1|1:1:0:0:openMeteo:'
        '${settings.startUtc!.millisecondsSinceEpoch}:-'
        ':$_weatherArrivalKey';

    await _pumpApp(
      tester,
      environment: settings.toJson(),
      extraPrefs: {
        'environment_cache_v4': jsonEncode({
          'version': 1,
          'entries': {
            cacheKey: {'savedAtMs': 1, 'data': cached.toJson()},
          },
        }),
      },
    );

    // Кэш восстановлен без сети.
    expect(osm.calls, 0);

    // «Применить» без изменений должен пересчитать окружение: в кэше мог
    // остаться результат с предупреждением, например без погоды.
    await tester.tap(find.byKey(const ValueKey('pace-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pace-settings-weather')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('environment-weather-apply')));
    await tester.pumpAndSettle();

    expect(osm.calls, 1);

    // Контроллер ключа освобождается с задержкой: дать таймеру сработать.
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('переключение источника погоды восстанавливает его кэш', (
    tester,
  ) async {
    final osm = _CountingOsm();
    final openMeteo = _CountingWeather();
    final visualCrossing = _CountingWeather();
    debugEnvironmentServiceOverride = EnvironmentService(
      osm: osm,
      weather: openMeteo,
      visualCrossing: visualCrossing,
      raster: const NoopRasterCoverageProvider(),
    );
    usePhoneSize(tester);

    final now = DateTime.now();
    // Время старта диалог берёт из первой колонки лимитов: 08:00.
    final start = DateTime(now.year, now.month, now.day + 1, 8);
    const openMeteoSource = WeatherSource.openMeteo;
    final settings = EnvironmentSettings(
      surfaceEnabled: true,
      weatherEnabled: true,
      weatherSource: openMeteoSource,
      startUtc: start.toUtc(),
    );
    final vcSettings = settings.copyWith(
      weatherSource: WeatherSource.visualCrossing,
    );
    final trackKey =
        '${trackDistanceKey('GRUT', 'T100')}/primary/primary.gpx/1';
    String cacheKey(EnvironmentSettings value) =>
        '$trackKey|worldcover-2021@1|1:1:0:0:'
        '${value.weatherSource.name}:'
        '${value.startUtc!.millisecondsSinceEpoch}:-'
        ':$_weatherArrivalKey';

    final openMeteoCached = EnvironmentData(
      settings: settings,
      surface: _cachedEnvironment().surface,
      surfaceCoverage: 1,
    );
    final visualCrossingCached = EnvironmentData(
      settings: vcSettings,
      surface: _cachedEnvironment().surface,
      surfaceCoverage: 1,
    );

    await _pumpApp(
      tester,
      environment: settings.toJson(),
      extraPrefs: {
        'environment_cache_v4': jsonEncode({
          'version': 1,
          'entries': {
            cacheKey(settings): {
              'savedAtMs': 1,
              'data': openMeteoCached.toJson(),
            },
            cacheKey(vcSettings): {
              'savedAtMs': 2,
              'data': visualCrossingCached.toJson(),
            },
          },
        }),
      },
    );

    expect(osm.calls, 0);
    expect(openMeteo.calls, 0);

    await tester.tap(find.byKey(const ValueKey('pace-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pace-settings-weather')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('environment-weather-source-visualCrossing')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('environment-weather-apply')));
    await tester.pumpAndSettle();

    // Для второго источника уже есть скачанный результат: сеть не нужна.
    expect(openMeteo.calls, 0);
    expect(visualCrossing.calls, 0);
    expect(osm.calls, 0);

    // Возврат к первому источнику тоже берёт его прежний кэш.
    await tester.tap(find.byKey(const ValueKey('pace-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pace-settings-weather')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('environment-weather-source-openMeteo')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('environment-weather-apply')));
    await tester.pumpAndSettle();

    expect(openMeteo.calls, 0);
    expect(visualCrossing.calls, 0);
    expect(osm.calls, 0);

    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('пояс старта определяется один раз и сохраняется', (
    tester,
  ) async {
    final osm = _CountingOsm();
    final weather = _CountingWeather();
    final resolver = _FakeZoneResolver(
      const StartTimeZoneInfo(offsetMinutes: 9 * 60, zoneId: 'Asia/Tokyo'),
    );
    debugEnvironmentServiceOverride = EnvironmentService(
      osm: osm,
      weather: weather,
      raster: _GroundRaster(),
      timeZoneResolver: resolver,
    );
    usePhoneSize(tester);

    final now = DateTime.now();
    final wall = DateTime(now.year, now.month, now.day + 1, 5);
    final settings = EnvironmentSettings(
      surfaceEnabled: true,
      weatherEnabled: true,
      startUtc: raceUtcFromLocal(wall, wall.timeZoneOffset.inMinutes),
      startWallMs: wallClockMs(wall),
    );

    await _pumpApp(tester, environment: settings.toJson());

    expect(resolver.calls, 1);
    expect(weather.calls, 1);

    await tester.tap(find.byKey(const ValueKey('pace-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pace-settings-weather')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Asia/Tokyo'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    // Повторное обновление не ходит за поясом ещё раз.
    await tester.tap(find.byKey(const ValueKey('pace-refresh-environment')));
    await tester.pumpAndSettle();
    expect(resolver.calls, 1);

    await tester.pump(const Duration(seconds: 1));
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('ultra_state_v1')!) as Map;
    final environment = saved['tables']['GRUT']['T100']['environment'] as Map;
    expect(environment['startOffsetMinutes'], 540);
    expect(environment['startZoneId'], 'Asia/Tokyo');
  });

  testWidgets('пустой план: погода берёт время прибытия из лимитов', (
    tester,
  ) async {
    final weather = _RecordingWeather();
    debugEnvironmentServiceOverride = EnvironmentService(
      osm: _CountingOsm(),
      weather: weather,
      raster: const NoopRasterCoverageProvider(),
    );
    usePhoneSize(tester);

    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day + 1, 8);
    final settings = EnvironmentSettings(
      weatherEnabled: true,
      startUtc: start.toUtc(),
    );
    SharedPreferences.setMockInitialValues({
      'app_mode_v1': 'simple',
      'ultra_state_v1': jsonEncode(_limitState(environment: settings.toJson())),
    });
    debugParseTrackSynchronously = true;
    debugTrackFileStoreOverride = _MemoryTrackStore({
      '${trackDistanceKey('GRUT', 'T100')}/primary.gpx': File(
        'test/fixtures/GRUT100 - T100.gpx',
      ).readAsStringSync(),
    });

    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mode-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ultra').last);
    await tester.pumpAndSettle();

    expect(weather.queries, isNotEmpty);
    final last = weather.queries
        .map((query) => query.timeUtc)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    // Финиш по лимитам — через 49 часов. Плоский темп 6:00 дал бы ~11 ч.
    expect(last.difference(start.toUtc()).inHours, inInclusiveRange(48, 49));
  });
}
