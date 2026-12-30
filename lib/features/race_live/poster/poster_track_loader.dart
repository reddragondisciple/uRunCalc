/// Выбор трека для фона-карты: личный, а при его отсутствии официальный.
library;

import 'package:flutter/foundation.dart' show debugPrint;

import '../../gpx/track_parse.dart' show PickedTrackFile;
import '../../gpx/track_parse_async.dart';
import 'poster_track.dart';
import 'poster_track_store.dart';

typedef OfficialPosterTrackReader = Future<String?> Function(
  String eventName,
  String distanceName,
);

/// Загружает упрощённую геометрию личного трека или официального GPX.
class PosterTrackLoader {
  PosterTrackLoader({this.geometryStore, this.officialTrackReader});

  final PosterGeometryStore? geometryStore;
  final OfficialPosterTrackReader? officialTrackReader;
  PosterGeometryStore? _openedStore;

  Future<PosterGeometryStore> _store() async {
    final injected = geometryStore;
    if (injected != null) return injected;
    final opened = _openedStore;
    if (opened != null) return opened;
    try {
      return _openedStore = await openPosterGeometryStore();
    } catch (error) {
      debugPrint('uRunCalc: хранилище геометрии недоступно: $error');
      return _openedStore = MemoryPosterGeometryStore();
    }
  }

  Future<PosterTrackSource?> load({
    required String? personalTrackId,
    required String eventName,
    required String distanceName,
  }) async {
    if (personalTrackId != null && personalTrackId.isNotEmpty) {
      try {
        final geometry = await (await _store()).load(personalTrackId);
        if (geometry != null && !geometry.isEmpty) {
          return PosterTrackSource(
            geometry: geometry,
            origin: PosterTrackOrigin.personal,
          );
        }
      } catch (error) {
        debugPrint('uRunCalc: не удалось прочитать личный трек: $error');
      }
    }

    try {
      final reader = officialTrackReader ?? readOfficialPosterTrackGpx;
      final content = await reader(eventName, distanceName);
      if (content == null) return null;
      final parsed = (await parseTrackFileAsync(
        PickedTrackFile(name: 'official.gpx', content: content),
        withCandidates: false,
      )).parsed;
      if (parsed == null) return null;
      final geometry = PosterTrackGeometry.fromGpx(parsed.track);
      if (geometry.isEmpty) return null;
      return PosterTrackSource(
        geometry: geometry,
        origin: PosterTrackOrigin.official,
      );
    } catch (error) {
      debugPrint('uRunCalc: не удалось прочитать официальный трек: $error');
      return null;
    }
  }
}
