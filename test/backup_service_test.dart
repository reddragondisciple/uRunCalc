import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/backup/backup_archive.dart';
import 'package:ultra_run_calc/features/backup/backup_service_io.dart';

Future<void> _writeFile(Directory root, String relative, String content) async {
  final file = File(
    '${root.path}${Platform.pathSeparator}'
    '${relative.split('/').join(Platform.pathSeparator)}',
  );
  await file.parent.create(recursive: true);
  await file.writeAsString(content);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tracks;
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    tracks = await Directory.systemTemp.createTemp('uruncalc-backup-test-');
  });

  tearDown(() async {
    if (await tracks.exists()) await tracks.delete(recursive: true);
  });

  test('backup includes preferences and tracks but skips caches', () async {
    await preferences.setString('app_mode_v1', 'ultra');
    await preferences.setString('environment_cache_v4_ultra', 'cache');
    await preferences.setString('visual_crossing_api_key_v1', 'secret');
    await _writeFile(tracks, 'event/primary.gpx', '<gpx/>');

    final service = IoBackupService(
      preferences: preferences,
      tracksRoot: tracks,
      clock: () => DateTime.utc(2026, 12, 8, 20, 30),
    );

    final bundle = BackupArchive.decode(await service.createBackup());

    expect(bundle.preferences['app_mode_v1'], 'ultra');
    expect(
      bundle.preferences.containsKey('environment_cache_v4_ultra'),
      isFalse,
    );
    expect(
      bundle.preferences.containsKey('visual_crossing_api_key_v1'),
      isFalse,
    );
    expect(bundle.tracks, hasLength(1));
    expect(bundle.tracks.single.relativePath, 'event/primary.gpx');
    expect(utf8.decode(bundle.tracks.single.bytes), '<gpx/>');
  });

  test('restore replaces preferences and writes track files', () async {
    await preferences.setString('stale_key', 'stale');
    await _writeFile(tracks, 'old/primary.gpx', '<old/>');
    final bytes = BackupArchive.encode(
      preferences: <String, Object?>{
        'app_mode_v1': 'pace',
        'counter': 2,
        'flags': <String>['a', 'b'],
      },
      tracks: <BackupTrackFile>[
        BackupTrackFile(
          relativePath: 'event/primary.gpx',
          bytes: Uint8List.fromList(utf8.encode('<gpx/>')),
        ),
      ],
      createdAt: DateTime.utc(2026, 12, 8),
    );

    final service = IoBackupService(
      preferences: preferences,
      tracksRoot: tracks,
    );
    final result = await service.restore(bytes);

    expect(result.preferences, 3);
    expect(result.tracks, 1);
    expect(preferences.getString('app_mode_v1'), 'pace');
    expect(preferences.getInt('counter'), 2);
    expect(preferences.getStringList('flags'), <String>['a', 'b']);
    expect(preferences.getString('stale_key'), isNull);

    final restored = File(
      '${tracks.path}${Platform.pathSeparator}event'
      '${Platform.pathSeparator}primary.gpx',
    );
    expect(await restored.readAsString(), '<gpx/>');
  });

  test('restore keeps cache keys that are not part of the backup', () async {
    await preferences.setString('environment_cache_v4_ultra', 'cache');
    final bytes = BackupArchive.encode(
      preferences: const <String, Object?>{},
      tracks: const <BackupTrackFile>[],
      createdAt: DateTime.utc(2026, 12, 8),
    );

    final service = IoBackupService(
      preferences: preferences,
      tracksRoot: tracks,
    );
    await service.restore(bytes);

    expect(preferences.getString('environment_cache_v4_ultra'), 'cache');
  });

  test('cache keys are never restored', () async {
    final bytes = BackupArchive.encode(
      preferences: <String, Object?>{
        'environment_cache_v4_ultra': 'from-backup',
        'app_mode_v1': 'pace',
      },
      tracks: const <BackupTrackFile>[],
      createdAt: DateTime.utc(2026, 12, 8),
    );

    final service = IoBackupService(
      preferences: preferences,
      tracksRoot: tracks,
    );
    await service.restore(bytes);

    expect(preferences.getString('environment_cache_v4_ultra'), isNull);
    expect(preferences.getString('app_mode_v1'), 'pace');
  });
}
