import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_log.dart';

void main() {
  setUp(() {
    AppLog.clear();
    AppLog.installSink(null);
  });

  test('keeps only the last entries', () {
    for (var index = 0; index < AppLog.maxEntries + 12; index++) {
      AppLog.info('entry $index');
    }

    expect(AppLog.entries, hasLength(AppLog.maxEntries));
    expect(AppLog.entries.first.message, 'entry 12');
    expect(AppLog.entries.last.message, 'entry ${AppLog.maxEntries + 11}');
  });

  test('trims very long messages', () {
    AppLog.info('x' * (AppLog.maxMessageLength + 50));

    expect(AppLog.entries.single.message.length, AppLog.maxMessageLength + 1);
    expect(AppLog.entries.single.message, endsWith('…'));
  });

  test('problems contain warnings and errors only', () {
    AppLog.debug('debug');
    AppLog.info('info');
    AppLog.warning('warning');
    AppLog.error('error', StackTrace.current);

    expect(AppLog.problems.map((entry) => entry.message), ['warning', 'error']);
  });

  test('report includes levels and stacks', () {
    AppLog.error('boom', StackTrace.fromString('#0 test'));

    final report = AppLog.report();

    expect(report, contains('[ERROR] boom'));
    expect(report, contains('#0 test'));
  });

  test('sink receives new entries and ignores failures', () {
    final seen = <String>[];
    AppLog.installSink((entry) => seen.add(entry.message));

    AppLog.info('one');
    AppLog.error('two');

    expect(seen, ['one', 'two']);

    AppLog.installSink((_) => throw StateError('disk is full'));
    AppLog.info('three');
    expect(AppLog.entries.last.message, 'three');
  });
}
