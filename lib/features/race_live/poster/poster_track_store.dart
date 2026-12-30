/// Хранилище упрощённой геометрии личных треков и чтение официального GPX.
library;

import 'poster_track.dart';
import 'poster_track_store_stub.dart'
    if (dart.library.io) 'poster_track_store_io.dart'
    as impl;

/// Файловое хранилище геометрии по идентификатору трека.
abstract class PosterGeometryStore {
  Future<void> save(String trackId, PosterTrackGeometry geometry);

  Future<PosterTrackGeometry?> load(String trackId);

  Future<void> delete(String trackId);
}

/// Память: используется на web и в тестах.
class MemoryPosterGeometryStore implements PosterGeometryStore {
  final Map<String, PosterTrackGeometry> _items = {};

  @override
  Future<void> save(String trackId, PosterTrackGeometry geometry) async {
    _items[trackId] = geometry;
  }

  @override
  Future<PosterTrackGeometry?> load(String trackId) async => _items[trackId];

  @override
  Future<void> delete(String trackId) async {
    _items.remove(trackId);
  }
}

/// Открывает хранилище геометрии на платформе.
Future<PosterGeometryStore> openPosterGeometryStore() =>
    impl.openPosterGeometryStore();

/// Читает официальный GPX дистанции, если он загружен в приложении.
Future<String?> readOfficialPosterTrackGpx(
  String eventName,
  String distanceName,
) => impl.readOfficialPosterTrackGpx(eventName, distanceName);
