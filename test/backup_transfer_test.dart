import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/backup/backup_transfer_base.dart';

void main() {
  test('unsupported transfer is a safe no-op', () async {
    const transfer = UnsupportedBackupTransfer();

    expect(transfer.isSupported, isFalse);
    expect(await transfer.pickBackup(), isNull);
    expect(
      await transfer.saveBackup(
        Uint8List.fromList(<int>[1, 2, 3]),
        suggestedName: 'backup.zip',
      ),
      isFalse,
    );
  });
}
