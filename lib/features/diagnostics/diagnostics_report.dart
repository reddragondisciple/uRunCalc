import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/app_log.dart';
import '../../core/app_strings.dart';
import '../../core/log_file.dart';

/// Собирает текст диагностического отчёта для пользователя.
///
/// Отчёт не уходит в сеть сам: его копируют или открывают в GitHub issue.
class DiagnosticsReport {
  DiagnosticsReport._();

  static const int maxReportChars = 16000;
  static const int maxIssueBodyChars = 2000;

  static Future<String> build({PackageInfo? info}) async {
    final package = info ?? await _packageInfo();
    final version = package == null
        ? 'неизвестно'
        : '${package.version}+${package.buildNumber}';
    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;

    String tail;
    try {
      tail = await readLogTail(maxChars: 10000);
    } catch (_) {
      tail = '';
    }
    if (tail.isEmpty) tail = AppLog.report(limit: 100);

    final problems = AppLog.problems;
    final problemText = problems.isEmpty
        ? AppStrings.diagnosticsEmpty
        : problems.map((entry) => entry.format(withStack: true)).join('\n');

    final buffer = StringBuffer()
      ..writeln('uRunCalc diagnostics')
      ..writeln('Версия: $version')
      ..writeln('Платформа: $platform')
      ..writeln('Время: ${DateTime.now().toIso8601String()}')
      ..writeln('Файл журнала: ${logFilePath ?? 'недоступен'}')
      ..writeln()
      ..writeln('--- ошибки текущей сессии ---')
      ..writeln(problemText)
      ..writeln()
      ..writeln('--- журнал ---')
      ..writeln(tail.isEmpty ? AppStrings.diagnosticsEmpty : tail);

    final text = buffer.toString();
    if (text.length <= maxReportChars) return text;
    return text.substring(0, maxReportChars);
  }

  /// Ссылка на новое issue с телом отчёта. GitHub ограничивает длину URL,
  /// поэтому тело обрезается.
  static Uri issueUri(String report) {
    final body = report.length <= maxIssueBodyChars
        ? report
        : report.substring(0, maxIssueBodyChars);
    final repository = Uri.parse(AppStrings.repositoryUrl);
    return repository.replace(
      path: '${repository.path}/issues/new',
      queryParameters: <String, String>{
        'title': 'Диагностика uRunCalc',
        'body': body,
      },
    );
  }

  static Future<PackageInfo?> _packageInfo() async {
    try {
      return await PackageInfo.fromPlatform();
    } catch (error) {
      debugPrint('uRunCalc: версия приложения недоступна: $error');
      return null;
    }
  }
}
