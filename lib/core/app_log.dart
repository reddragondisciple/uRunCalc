import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Уровень записи журнала.
enum AppLogLevel { debug, info, warning, error }

/// Одна запись кольцевого журнала.
class AppLogEntry {
  const AppLogEntry({
    required this.time,
    required this.level,
    required this.message,
    this.stack,
  });

  final DateTime time;
  final AppLogLevel level;
  final String message;
  final StackTrace? stack;

  String format({bool withStack = true}) {
    final buffer = StringBuffer()
      ..write(time.toIso8601String())
      ..write(' [')
      ..write(level.name.toUpperCase())
      ..write('] ')
      ..write(message);
    if (withStack && stack != null) {
      buffer
        ..writeln()
        ..write(stack);
    }
    return buffer.toString();
  }
}

typedef AppLogSink = void Function(AppLogEntry entry);

/// Кольцевой журнал в памяти и необязательный файловый приёмник.
///
/// Журнал не отправляется в сеть автоматически. Пользователь открывает
/// «Диагностику» и сам решает, копировать отчёт или открыть issue.
class AppLog {
  AppLog._();

  /// Сколько записей держим в памяти.
  static const int maxEntries = 300;

  /// Ограничение на длину одного сообщения: плагины иногда печатают
  /// многокилобайтные дампы.
  static const int maxMessageLength = 4000;

  static final List<AppLogEntry> _entries = <AppLogEntry>[];
  static AppLogSink? _sink;
  static bool _insideSink = false;

  /// Увеличивается при каждой новой записи. Нужен экранам журнала.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Подключает файловый или другой приёмник; `null` — только память.
  static void installSink(AppLogSink? sink) {
    _sink = sink;
  }

  static void debug(String message) => _add(AppLogLevel.debug, message, null);

  static void info(String message) => _add(AppLogLevel.info, message, null);

  static void warning(String message, [StackTrace? stack]) =>
      _add(AppLogLevel.warning, message, stack);

  static void error(String message, [StackTrace? stack]) =>
      _add(AppLogLevel.error, message, stack);

  static List<AppLogEntry> get entries =>
      List<AppLogEntry>.unmodifiable(_entries);

  /// Последние [limit] записей в хронологическом порядке.
  static List<AppLogEntry> recent({int limit = 100}) {
    if (limit <= 0) return const [];
    final from = _entries.length > limit ? _entries.length - limit : 0;
    return List<AppLogEntry>.unmodifiable(_entries.sublist(from));
  }

  /// Ошибки и предупреждения текущей сессии.
  static List<AppLogEntry> get problems => List<AppLogEntry>.unmodifiable(
    _entries.where((entry) => entry.level.index >= AppLogLevel.warning.index),
  );

  /// Текстовый отчёт по последним записям.
  static String report({int limit = 100}) {
    final items = recent(limit: limit);
    if (items.isEmpty) return '';
    return items.map((entry) => entry.format()).join('\n');
  }

  static void clear() {
    _entries.clear();
    revision.value++;
  }

  static void _add(AppLogLevel level, String message, StackTrace? stack) {
    final text = _trim(message);
    if (text.isEmpty) return;
    _entries.add(
      AppLogEntry(
        time: DateTime.now(),
        level: level,
        message: text,
        stack: stack,
      ),
    );
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    revision.value++;

    final sink = _sink;
    if (sink == null || _insideSink) return;
    _insideSink = true;
    try {
      sink(_entries.last);
    } catch (error) {
      // Важно не звать debugPrint: он сам попадает в журнал и может
      // зациклить запись в недоступный файл.
      developer.log('uRunCalc: не удалось записать журнал: $error');
    } finally {
      _insideSink = false;
    }
  }

  static String _trim(String message) {
    final oneLine = message.trim();
    if (oneLine.length <= maxMessageLength) return oneLine;
    return '${oneLine.substring(0, maxMessageLength)}…';
  }
}
