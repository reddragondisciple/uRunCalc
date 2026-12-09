import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_reload.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/backup/backup_dialog.dart';
import 'package:ultra_run_calc/features/backup/backup_service.dart';
import 'package:ultra_run_calc/features/backup/backup_transfer_base.dart';

class _FakeTransfer implements BackupTransfer {
  _FakeTransfer({this.backup, this.supported = true});

  Uint8List? backup;
  Uint8List? saved;
  final bool supported;

  @override
  bool get isSupported => supported;

  @override
  Future<Uint8List?> pickBackup() async => backup;

  @override
  Future<bool> saveBackup(
    Uint8List bytes, {
    required String suggestedName,
  }) async {
    saved = bytes;
    return true;
  }
}

class _FakeService implements BackupService {
  _FakeService({
    this.created,
    this.restoreError,
    this.restoredResult = const BackupRestoreResult(preferences: 2, tracks: 1),
  });

  Uint8List? created;
  Uint8List? restored;
  final Object? restoreError;
  final BackupRestoreResult restoredResult;

  @override
  Future<Uint8List> createBackup() async =>
      created ?? Uint8List.fromList(<int>[1, 2, 3]);

  @override
  Future<BackupRestoreResult> restore(Uint8List bytes) async {
    if (restoreError != null) throw restoreError!;
    restored = bytes;
    return restoredResult;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppReload.instance.revision.value = 0;
  });

  Future<void> pumpDialog(
    WidgetTester tester, {
    required BackupService service,
    required BackupTransfer transfer,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const ValueKey('open-backup'),
              onPressed: () => showBackupDialog(
                context,
                openService: () async => service,
                transfer: transfer,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-backup')));
    await tester.pumpAndSettle();
  }

  testWidgets('export writes a backup and reports success', (tester) async {
    final transfer = _FakeTransfer();
    final service = _FakeService(created: Uint8List.fromList(<int>[4, 5, 6]));
    await pumpDialog(tester, service: service, transfer: transfer);

    await tester.tap(find.byKey(const ValueKey('backup-export')));
    await tester.pumpAndSettle();

    expect(transfer.saved, <int>[4, 5, 6]);
    expect(find.text(AppStrings.backupExported), findsOneWidget);
  });

  testWidgets('import confirms and restores the archive', (tester) async {
    final backup = BackupArchive.encode(
      preferences: <String, Object?>{'app_mode_v1': 'pace'},
      tracks: <BackupTrackFile>[
        BackupTrackFile(
          relativePath: 'event/primary.gpx',
          bytes: Uint8List.fromList(utf8.encode('<gpx/>')),
        ),
      ],
      createdAt: DateTime.utc(2026, 12, 8),
    );
    final transfer = _FakeTransfer(backup: backup);
    final service = _FakeService();
    await pumpDialog(tester, service: service, transfer: transfer);

    await tester.tap(find.byKey(const ValueKey('backup-import')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.backupConfirmTitle), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('backup-confirm-restore')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.backupRestoredTitle), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('backup-restored-done')));
    await tester.pumpAndSettle();

    expect(service.restored, backup);
    expect(AppReload.instance.revision.value, 1);
  });

  testWidgets('restore reports where the safety copy was saved', (
    tester,
  ) async {
    final backup = BackupArchive.encode(
      preferences: const <String, Object?>{},
      tracks: const <BackupTrackFile>[],
      createdAt: DateTime.utc(2026, 12, 9),
    );
    final service = _FakeService(
      restoredResult: const BackupRestoreResult(
        preferences: 1,
        tracks: 0,
        safetyCopyPath: '/data/backups/uruncalc-before-restore.zip',
      ),
    );
    await pumpDialog(
      tester,
      service: service,
      transfer: _FakeTransfer(backup: backup),
    );

    await tester.tap(find.byKey(const ValueKey('backup-import')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('backup-confirm-restore')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('/data/backups/uruncalc-before-restore.zip'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('backup-restored-done')));
    await tester.pumpAndSettle();
  });

  testWidgets('restore warns when the safety copy failed', (tester) async {
    final backup = BackupArchive.encode(
      preferences: const <String, Object?>{},
      tracks: const <BackupTrackFile>[],
      createdAt: DateTime.utc(2026, 12, 9),
    );
    final service = _FakeService(
      restoredResult: const BackupRestoreResult(
        preferences: 1,
        tracks: 0,
        safetyCopyFailed: true,
      ),
    );
    await pumpDialog(
      tester,
      service: service,
      transfer: _FakeTransfer(backup: backup),
    );

    await tester.tap(find.byKey(const ValueKey('backup-import')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('backup-confirm-restore')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.backupSafetyCopyFailed), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backup-restored-done')));
    await tester.pumpAndSettle();
  });

  testWidgets('invalid archive shows an error', (tester) async {
    final transfer = _FakeTransfer(backup: Uint8List.fromList(<int>[1, 2, 3]));
    await pumpDialog(
      tester,
      service: _FakeService(
        restoreError: const BackupException(AppStrings.backupInvalid),
      ),
      transfer: transfer,
    );

    await tester.tap(find.byKey(const ValueKey('backup-import')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('backup-confirm-restore')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.backupInvalid), findsOneWidget);
  });

  testWidgets('web-like transfer explains the limitation', (tester) async {
    await pumpDialog(
      tester,
      service: _FakeService(),
      transfer: _FakeTransfer(supported: false),
    );

    expect(find.text(AppStrings.backupUnsupported), findsOneWidget);
    expect(find.byKey(const ValueKey('backup-export')), findsNothing);
    expect(find.byKey(const ValueKey('backup-import')), findsNothing);
  });
}
