/// Файловый журнал диагностики.
///
/// На нативных платформах пишет кольцевой файл `<каталог>/logs/uruncalc.log`,
/// на web остаётся только память.
library;

import 'log_file_stub.dart' if (dart.library.io) 'log_file_io.dart' as impl;

/// Включает файловый журнал. `null` — только память.
void configureLogFile(String? rootPath, {int maxBytes = 512 * 1024}) =>
    impl.configureLogFile(rootPath, maxBytes: maxBytes);

/// Путь к текущему файлу журнала или `null`.
String? get logFilePath => impl.logFilePath;

/// Читает хвост журнала, включая предыдущий файл после ротации.
Future<String> readLogTail({int maxChars = 20000}) =>
    impl.readLogTail(maxChars: maxChars);

/// Дожидается записи всех поставленных в очередь строк.
Future<void> flushLogFile() => impl.flushLogFile();
