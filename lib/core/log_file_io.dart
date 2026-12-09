import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'app_log.dart';

File? _file;
File? _previousFile;
Future<void> _queue = Future<void>.value();
int _maxBytes = 512 * 1024;

void configureLogFile(String? rootPath, {int maxBytes = 512 * 1024}) {
  _maxBytes = maxBytes;
  if (rootPath == null || rootPath.isEmpty) {
    _file = null;
    _previousFile = null;
    AppLog.installSink(null);
    return;
  }
  final directory = Directory(rootPath);
  final file = File('${directory.path}${Platform.pathSeparator}uruncalc.log');
  _file = file;
  _previousFile = File('${file.path}.1');
  AppLog.installSink(_schedule);
}

String? get logFilePath => _file?.path;

Future<void> flushLogFile() => _queue;

Future<String> readLogTail({int maxChars = 20000}) async {
  final current = _file;
  if (current == null) return '';
  final buffer = StringBuffer();
  try {
    final previous = _previousFile;
    if (previous != null && await previous.exists()) {
      buffer.write(await previous.readAsString());
    }
    if (await current.exists()) buffer.write(await current.readAsString());
  } catch (error) {
    developer.log('uRunCalc: не удалось прочитать журнал: $error');
    return '';
  }
  final text = buffer.toString();
  if (text.length <= maxChars) return text;
  return text.substring(text.length - maxChars);
}

void _schedule(AppLogEntry entry) {
  _queue = _queue.then((_) => _append(entry)).catchError((Object error) {
    developer.log('uRunCalc: не удалось записать журнал: $error');
  });
}

Future<void> _append(AppLogEntry entry) async {
  final file = _file;
  if (file == null) return;
  await file.parent.create(recursive: true);
  if (await file.exists() && await file.length() >= _maxBytes) {
    await _rotate(file);
  }
  await file.writeAsString(
    '${entry.format()}\n',
    mode: FileMode.append,
    flush: false,
  );
}

Future<void> _rotate(File file) async {
  final previous = _previousFile;
  if (previous == null) return;
  try {
    if (await previous.exists()) await previous.delete();
    if (await file.exists()) await file.rename(previous.path);
  } catch (error) {
    // Если переименовать не удалось, просто дописываем дальше: журнал
    // важнее строгой ротации.
    developer.log('uRunCalc: не удалось повернуть журнал: $error');
  }
}
