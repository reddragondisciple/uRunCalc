import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_log.dart';
import 'package:ultra_run_calc/core/log_file.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('uruncalc-log-test-');
    AppLog.clear();
  });

  tearDown(() async {
    configureLogFile(null);
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('writes entries and reads the tail back', () async {
    configureLogFile(root.path, maxBytes: 10 * 1024);

    AppLog.info('first line');
    AppLog.error('second line', StackTrace.fromString('#0 stack'));
    await flushLogFile();

    final tail = await readLogTail();
    expect(tail, contains('[INFO] first line'));
    expect(tail, contains('[ERROR] second line'));
    expect(tail, contains('#0 stack'));
    expect(logFilePath, endsWith('uruncalc.log'));
  });

  test('rotates the file and keeps the previous part', () async {
    configureLogFile(root.path, maxBytes: 120);

    for (var index = 0; index < 12; index++) {
      AppLog.info('entry number $index with some padding text');
      await flushLogFile();
    }

    final current = File(logFilePath!);
    final previous = File('${current.path}.1');
    expect(await current.exists(), isTrue);
    expect(await previous.exists(), isTrue);

    final tail = await readLogTail(maxChars: 4000);
    expect(tail, contains('entry number 11'));
    expect(tail, contains('entry number 10'));
  });

  test('tail is truncated to the requested size', () async {
    configureLogFile(root.path, maxBytes: 10 * 1024);
    AppLog.info('abcdefghij');
    await flushLogFile();

    final tail = await readLogTail(maxChars: 8);
    expect(tail.length, 8);
    expect(tail, 'defghij\n');
  });
}
