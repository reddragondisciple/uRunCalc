import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/track_store.dart';
import 'package:ultra_run_calc/main.dart';

import 'elevation_row_widget_test.dart' show usePhoneSize;

String _fileKey(String event, String distance, String fileName) =>
    '${trackDistanceKey(event, distance)}/$fileName';

Map<String, dynamic> _trackMeta() => <String, dynamic>{
  'relativePath': 'primary.gpx',
  'originalName': 'primary.gpx',
  'importedAtMs': 1,
  'points': 6,
  'lengthM': 1500,
  'ascentM': 200,
  'descentM': 200,
  'hasElevation': true,
  'offsetM': 0,
};

Map<String, dynamic> _table({
  required bool mountain,
  String? start,
  Map<String, dynamic>? tracks,
}) {
  final times = List<String>.filled(4, '');
  if (start != null) times[0] = start;
  return <String, dynamic>{
    'columns': 4,
    'fitTable': true,
    'seeded': true,
    'tableTimes': times,
    'tableDistances': <String>['0', '0.5', '1', '1.5'],
    'planTimes': List<String>.filled(4, ''),
    'planPaces': List<String>.filled(4, ''),
    'notes': List<String>.filled(4, ''),
    'water': List<String>.filled(4, ''),
    'food': List<String>.filled(4, ''),
    'mountain': <String, dynamic>{
      'enabled': mountain,
      'tracks': ?tracks,
      'anchor': <String, dynamic>{'kind': 'flat', 'flatPaceSec': 300.0},
    },
  };
}

Map<String, dynamic> _state({
  bool mountain = false,
  Map<String, dynamic>? tracks,
  String? start = '0800',
}) {
  return <String, dynamic>{
    'events': <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'GRUT',
        'distances': <Map<String, dynamic>>[
          <String, dynamic>{'name': 'T100', 'checkpoints': 6},
        ],
      },
    ],
    'selectedEvent': 'GRUT',
    'selectedDistance': 'T100',
    'tables': <String, dynamic>{
      'GRUT': <String, dynamic>{
        'T100': _table(mountain: mountain, tracks: tracks, start: start),
      },
    },
  };
}

Map<String, dynamic> _tracks({
  Map<String, dynamic>? primary,
  Map<String, dynamic>? backup,
  String active = 'primary',
}) {
  return <String, dynamic>{
    'active': active,
    'primary': ?primary,
    'backup': ?backup,
  };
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

class _FakeFileSelector extends FileSelectorPlatform {
  _FakeFileSelector({this.single});

  final XFile? single;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => single;

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => const [];
}

XFile _gpxFile(String path, String content) {
  return XFile.fromData(Uint8List.fromList(utf8.encode(content)), path: path);
}

String _fixture(String name) => File('test/fixtures/$name').readAsStringSync();

String _gpxWithElevations(List<int> elevations) {
  final points = StringBuffer();
  for (var i = 0; i < elevations.length; i++) {
    final lat = 56.0 + i * 0.0045;
    points.writeln(
      '<trkpt lat="${lat.toStringAsFixed(4)}" lon="38.0">'
      '<ele>${elevations[i]}</ele></trkpt>',
    );
  }
  return '<?xml version="1.0" encoding="UTF-8"?>'
      '<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">'
      '<trk><trkseg>$points</trkseg></trk></gpx>';
}

Future<void> _pumpApp(
  WidgetTester tester,
  Map<String, dynamic> state, {
  String mode = 'ultra',
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'app_mode_v1': mode,
    'ultra_state_v1': jsonEncode(state),
  });
  await tester.pumpWidget(const CalculatorApp());
  await tester.pumpAndSettle();
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('pace-settings-button')));
  await tester.pumpAndSettle();
}

Future<void> _tapSettingsItem(WidgetTester tester, String key) async {
  final item = find.byKey(ValueKey(key));
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<void> _importGpx(
  WidgetTester tester, {
  required String slot,
  String mode = 'gpx-mode-finish',
}) async {
  await _openSettings(tester);
  await _tapSettingsItem(tester, 'pace-settings-import-gpx');
  await tester.tap(find.byKey(ValueKey('gpx-slot-$slot')));
  await tester.pumpAndSettle();
  final modeButton = find.byKey(ValueKey(mode));
  if (modeButton.evaluate().isNotEmpty) {
    await tester.tap(modeButton);
    await tester.pumpAndSettle();
  }
}

void main() {
  late FileSelectorPlatform originalSelector;

  setUp(() {
    originalSelector = FileSelectorPlatform.instance;
    debugParseTrackSynchronously = true;
  });

  tearDown(() {
    FileSelectorPlatform.instance = originalSelector;
    debugParseTrackSynchronously = false;
    debugTrackFileStoreOverride = null;
  });

  testWidgets('primary import writes the track and enables mountain mode', (
    tester,
  ) async {
    usePhoneSize(tester);
    final store = _MemoryTrackStore(<String, String>{});
    debugTrackFileStoreOverride = store;
    FileSelectorPlatform.instance = _FakeFileSelector(
      single: _gpxFile('hill.gpx', _fixture('hill.gpx')),
    );

    await _pumpApp(tester, _state());

    await _importGpx(tester, slot: 'primary');

    expect(store.files[_fileKey('GRUT', 'T100', 'primary.gpx')], isNotNull);
    expect(find.byKey(const ValueKey('pace-elevation-label')), findsOneWidget);
    expect(find.text(AppStrings.paceTotalAscentLine('100')), findsOneWidget);
  });

  testWidgets('backup import plus slot switch reloads the other track', (
    tester,
  ) async {
    usePhoneSize(tester);
    final store = _MemoryTrackStore(<String, String>{
      _fileKey('GRUT', 'T100', 'primary.gpx'): _gpxWithElevations(<int>[
        300,
        400,
        500,
        500,
        400,
        300,
      ]),
    });
    debugTrackFileStoreOverride = store;
    FileSelectorPlatform.instance = _FakeFileSelector(
      single: _gpxFile('hill.gpx', _fixture('hill.gpx')),
    );

    await _pumpApp(
      tester,
      _state(mountain: true, tracks: _tracks(primary: _trackMeta())),
    );
    expect(find.text(AppStrings.paceTotalAscentLine('200')), findsOneWidget);

    // Резервного трека ещё нет: подтверждение замены не появляется.
    // После импорта активным становится резервный слот.
    await _importGpx(tester, slot: 'backup');
    expect(store.files[_fileKey('GRUT', 'T100', 'backup.gpx')], isNotNull);
    expect(find.text(AppStrings.paceTotalAscentLine('100')), findsOneWidget);

    // Переключаемся обратно на основной трек.
    await _openSettings(tester);
    await _tapSettingsItem(tester, 'pace-settings-track-slot');

    expect(find.text(AppStrings.paceTotalAscentLine('200')), findsOneWidget);
    expect(find.text(AppStrings.paceTotalAscentLine('100')), findsNothing);
  });

  testWidgets('replacing an existing primary track asks for confirmation', (
    tester,
  ) async {
    usePhoneSize(tester);
    final store = _MemoryTrackStore(<String, String>{
      _fileKey('GRUT', 'T100', 'primary.gpx'): _gpxWithElevations(<int>[
        300,
        400,
        500,
        500,
        400,
        300,
      ]),
    });
    debugTrackFileStoreOverride = store;
    FileSelectorPlatform.instance = _FakeFileSelector(
      single: _gpxFile('hill.gpx', _fixture('hill.gpx')),
    );

    await _pumpApp(
      tester,
      _state(mountain: true, tracks: _tracks(primary: _trackMeta())),
    );

    await _openSettings(tester);
    await _tapSettingsItem(tester, 'pace-settings-import-gpx');
    await tester.tap(find.byKey(const ValueKey('gpx-slot-primary')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.paceTrackImportOverwriteTitle), findsOneWidget);
    await tester.tap(find.text(AppStrings.paceTrackImportReplace));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gpx-mode-finish')));
    await tester.pumpAndSettle();

    expect(
      store.files[_fileKey('GRUT', 'T100', 'primary.gpx')],
      _fixture('hill.gpx'),
    );
    expect(find.text(AppStrings.paceTotalAscentLine('100')), findsOneWidget);
  });

  testWidgets('broken GPX shows an error and keeps the old table', (
    tester,
  ) async {
    usePhoneSize(tester);
    final store = _MemoryTrackStore(<String, String>{});
    debugTrackFileStoreOverride = store;
    FileSelectorPlatform.instance = _FakeFileSelector(
      single: _gpxFile('broken.gpx', '<gpx'),
    );

    await _pumpApp(tester, _state());

    await _importGpx(tester, slot: 'primary');

    expect(store.files, isEmpty);
    expect(find.byKey(const ValueKey('pace-elevation-label')), findsNothing);
    expect(
      find.textContaining(AppStrings.paceTrackParseErrorPrefix),
      findsOneWidget,
    );
  });
}
