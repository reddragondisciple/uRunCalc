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
  late Directory backups;
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    tracks = await Directory.systemTemp.createTemp('uruncalc-backup-test-');
    backups = await Directory.systemTemp.createTemp('uruncalc-backup-copies-');
  });

  tearDown(() async {
    if (await tracks.exists()) await tracks.delete(recursive: true);
    if (await backups.exists()) await backups.delete(recursive: true);
  });

  IoBackupService buildService({
    DateTime Function()? clock,
    int keep = 3,
    Directory? backupsRoot,
  }) => IoBackupService(
    preferences: preferences,
    tracksRoot: tracks,
    backupsRoot: backupsRoot ?? backups,
    clock: clock,
    maxSafetyCopies: keep,
  );

  test('backup includes preferences and tracks but skips caches', () async {
    await preferences.setString('app_mode_v1', 'ultra');
    await preferences.setString('environment_cache_v4_ultra', 'cache');
    await preferences.setString('visual_crossing_api_key_v1', 'secret');
    await _writeFile(tracks, 'event/primary.gpx', '<gpx/>');

    final backup = buildService(clock: () => DateTime.utc(2026, 12, 8, 20, 30));

    final bundle = BackupArchive.decode(await backup.createBackup());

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

    final result = await buildService().restore(bytes);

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

    await buildService().restore(bytes);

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

    await buildService().restore(bytes);

    expect(preferences.getString('environment_cache_v4_ultra'), isNull);
    expect(preferences.getString('app_mode_v1'), 'pace');
  });

  test('restore keeps previous data in a safety copy', () async {
    await preferences.setString('app_mode_v1', 'ultra');
    await _writeFile(tracks, 'old/primary.gpx', '<old/>');
    final bytes = BackupArchive.encode(
      preferences: <String, Object?>{'app_mode_v1': 'pace'},
      tracks: const <BackupTrackFile>[],
      createdAt: DateTime.utc(2026, 12, 9),
    );

    final result = await buildService(
      clock: () => DateTime.utc(2026, 12, 9, 10, 11, 12, 345),
    ).restore(bytes);

    expect(result.safetyCopyFailed, isFalse);
    expect(result.safetyCopyPath, isNotNull);
    final copy = File(result.safetyCopyPath!);
    expect(await copy.exists(), isTrue);
    final saved = BackupArchive.decode(await copy.readAsBytes());
    expect(saved.preferences['app_mode_v1'], 'ultra');
    expect(saved.tracks.single.relativePath, 'old/primary.gpx');
    expect(utf8.decode(saved.tracks.single.bytes), '<old/>');
    // Восстановление при этом всё равно применилось.
    expect(preferences.getString('app_mode_v1'), 'pace');
  });

  test('safety copies are pruned to the latest three', () async {
    var second = 0;
    final service = buildService(
      clock: () => DateTime(2026, 12, 9, 10, 0, second++),
    );
    final empty = BackupArchive.encode(
      preferences: const <String, Object?>{},
      tracks: const <BackupTrackFile>[],
      createdAt: DateTime.utc(2026, 12, 9),
    );

    final paths = <String>[];
    for (var i = 0; i < 5; i++) {
      final result = await service.restore(empty);
      expect(result.safetyCopyPath, isNotNull);
      paths.add(result.safetyCopyPath!);
    }

    final files = (await backups.list().toList()).whereType<File>().toList();
    expect(files, hasLength(3));
    for (final path in paths.sublist(2)) {
      expect(await File(path).exists(), isTrue);
    }
    for (final path in paths.take(2)) {
      expect(await File(path).exists(), isFalse);
    }
  });

  test('restore proceeds when the safety copy cannot be written', () async {
    final blocked = File(
      '${tracks.path}${Platform.pathSeparator}blocked-backups',
    );
    await blocked.writeAsString('not a directory');
    final bytes = BackupArchive.encode(
      preferences: <String, Object?>{'app_mode_v1': 'pace'},
      tracks: const <BackupTrackFile>[],
      createdAt: DateTime.utc(2026, 12, 9),
    );

    final result = await buildService(backupsRoot: Directory(blocked.path))
        .restore(bytes);

    expect(result.safetyCopyFailed, isTrue);
    expect(result.safetyCopyPath, isNull);
    expect(preferences.getString('app_mode_v1'), 'pace');
  });

  test('invalid archive creates no safety copy', () async {
    final bytes = Uint8List.fromList(<int>[1, 2, 3]);

    await expectLater(
      buildService().restore(bytes),
      throwsA(isA<BackupException>()),
    );
    expect(await backups.list().toList(), isEmpty);
    expect(await tracks.list().toList(), isEmpty);
  });
}
