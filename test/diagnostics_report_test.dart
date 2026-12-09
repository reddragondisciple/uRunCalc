import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:ultra_run_calc/core/app_log.dart';
import 'package:ultra_run_calc/features/diagnostics/diagnostics_report.dart';

PackageInfo _info() => PackageInfo(
  appName: 'uRunCalc',
  packageName: 'ultra_run_calc',
  version: '2.0.0',
  buildNumber: '2302',
);

void main() {
  setUp(() {
    AppLog.clear();
    AppLog.installSink(null);
  });

  test('report includes version, platform and current errors', () async {
    AppLog.error('boom', StackTrace.fromString('#0 trace'));

    final report = await DiagnosticsReport.build(info: _info());

    expect(report, contains('2.0.0+2302'));
    expect(report, contains('uRunCalc diagnostics'));
    expect(report, contains('--- ошибки текущей сессии ---'));
    expect(report, contains('boom'));
    expect(report, contains('#0 trace'));
  });

  test('report falls back to in-memory log when no file exists', () async {
    AppLog.info('memory entry');

    final report = await DiagnosticsReport.build(info: _info());

    expect(report, contains('[INFO] memory entry'));
  });

  test('issue uri points to the repository and carries the report', () {
    final uri = DiagnosticsReport.issueUri('report body');

    expect(uri.host, 'github.com');
    expect(uri.path, '/reddragondisciple/uRunCalc/issues/new');
    expect(uri.queryParameters['body'], 'report body');
  });

  test('long issue bodies are truncated', () {
    final uri = DiagnosticsReport.issueUri('x' * 5000);

    expect(
      uri.queryParameters['body']!.length,
      DiagnosticsReport.maxIssueBodyChars,
    );
  });
}
