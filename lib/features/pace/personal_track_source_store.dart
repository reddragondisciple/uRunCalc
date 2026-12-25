/// Исходные GPX неразобранных личных треков.
///
/// Сводки лежат в `SharedPreferences`, а сырой GPX сохраняется только пока
/// трек не разобран: он нужен для кнопки «Разобрать ещё раз». После
/// успешного разбора файл удаляется.
library;

import 'personal_track_source_store_stub.dart'
    if (dart.library.io) 'personal_track_source_store_io.dart'
    as impl;

/// Хранилище исходных GPX по идентификатору трека.
abstract class PersonalTrackSourceStore {
  Future<void> write(String trackId, String content);

  Future<String?> read(String trackId);

  Future<bool> exists(String trackId);

  Future<void> delete(String trackId);
}

/// Память вместо файлов: web и тесты.
class MemoryPersonalTrackSourceStore implements PersonalTrackSourceStore {
  final Map<String, String> _items = {};

  @override
  Future<void> write(String trackId, String content) async {
    _items[trackId] = content;
  }

  @override
  Future<String?> read(String trackId) async => _items[trackId];

  @override
  Future<bool> exists(String trackId) async => _items.containsKey(trackId);

  @override
  Future<void> delete(String trackId) async {
    _items.remove(trackId);
  }
}

/// Открывает файловое хранилище на нативе или память на web.
Future<PersonalTrackSourceStore> openPersonalTrackSourceStore() =>
    impl.openPersonalTrackSourceStore();
