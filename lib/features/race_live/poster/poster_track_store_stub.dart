/// На web файловой системы нет: геометрия живёт в памяти, официальный
/// трек недоступен (импорт GPX в web тоже отключён).
library;

import 'poster_track_store.dart';

Future<PosterGeometryStore> openPosterGeometryStore() async =>
    MemoryPosterGeometryStore();

Future<String?> readOfficialPosterTrackGpx(
  String eventName,
  String distanceName,
) async => null;
