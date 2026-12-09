import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/backup/backup_archive.dart';

Uint8List _zip(Map<String, Object?> manifest, List<ArchiveFile> files) {
  final archive = Archive();
  archive.add(ArchiveFile.string('manifest.json', jsonEncode(manifest)));
  for (final file in files) {
    archive.add(file);
  }
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  test('roundtrip keeps preferences and track files', () {
    final bytes = BackupArchive.encode(
      preferences: <String, Object?>{
        'app_mode_v1': 'ultra',
        'counter': 3,
        'flags': <String>['a', 'b'],
      },
      tracks: <BackupTrackFile>[
        BackupTrackFile(
          relativePath: 'event/primary.gpx',
          bytes: Uint8List.fromList(utf8.encode('<gpx/>')),
        ),
      ],
      createdAt: DateTime.utc(2026, 12, 8, 20, 30),
    );

    final bundle = BackupArchive.decode(bytes);

    expect(bundle.preferences['app_mode_v1'], 'ultra');
    expect(bundle.preferences['counter'], 3);
    expect(bundle.preferences['flags'], <String>['a', 'b']);
    expect(bundle.tracks, hasLength(1));
    expect(bundle.tracks.single.relativePath, 'event/primary.gpx');
    expect(utf8.decode(bundle.tracks.single.bytes), '<gpx/>');
    expect(bundle.createdAt, DateTime.utc(2026, 12, 8, 20, 30));
  });

  test('not a zip is rejected', () {
    expect(
      () => BackupArchive.decode(Uint8List.fromList(<int>[1, 2, 3])),
      throwsA(isA<BackupException>()),
    );
  });

  test('foreign archive is rejected', () {
    final bytes = _zip(
      <String, Object?>{'format': 'other'},
      <ArchiveFile>[ArchiveFile.string('preferences.json', '{}')],
    );

    expect(() => BackupArchive.decode(bytes), throwsA(isA<BackupException>()));
  });

  test('newer format version is rejected', () {
    final bytes = _zip(
      <String, Object?>{
        'format': BackupArchive.format,
        'formatVersion': BackupArchive.formatVersion + 1,
      },
      <ArchiveFile>[ArchiveFile.string('preferences.json', '{}')],
    );

    expect(
      () => BackupArchive.decode(bytes),
      throwsA(
        isA<BackupException>().having(
          (error) => error.message,
          'message',
          contains('более новой'),
        ),
      ),
    );
  });

  test('path traversal in track names is rejected', () {
    final bytes = _zip(
      <String, Object?>{
        'format': BackupArchive.format,
        'formatVersion': BackupArchive.formatVersion,
      },
      <ArchiveFile>[
        ArchiveFile.string('preferences.json', '{}'),
        ArchiveFile.string('tracks/../evil.gpx', '<gpx/>'),
      ],
    );

    expect(() => BackupArchive.decode(bytes), throwsA(isA<BackupException>()));
  });
}
