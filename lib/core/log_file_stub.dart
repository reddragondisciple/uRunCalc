/// На web файлового журнала нет.
void configureLogFile(String? rootPath, {int maxBytes = 512 * 1024}) {}

String? get logFilePath => null;

Future<String> readLogTail({int maxChars = 20000}) async => '';

Future<void> flushLogFile() async {}
