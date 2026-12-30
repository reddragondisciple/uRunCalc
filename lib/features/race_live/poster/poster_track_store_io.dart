/// Файловое хранилище геометрии и чтение официальных треков дистанции.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../gpx/track_store.dart';
import 'poster_track.dart';
import 'poster_track_store.dart';

Future<PosterGeometryStore> openPosterGeometryStore() async {
  final support = await getApplicationSupportDirectory();
  return DirectoryPosterGeometryStore(
    Directory('${support.path}${Platform.pathSeparator}poster_tracks'),
  );
}

/// Читает активный официальный трек: основной слот, затем резервный.
Future<String?> readOfficialPosterTrackGpx(
  String eventName,
  String distanceName,
) async {
  final support = await getApplicationSupportDirectory();
  final files = DirectoryTrackFileStore(
    Directory('${support.path}${Platform.pathSeparator}tracks'),
  );
  final key = trackDistanceKey(eventName, distanceName);
  for (final fileName in const ['primary.gpx', 'backup.gpx']) {
    final content = await files.read(distanceKey: key, fileName: fileName);
    if (content != null) return content;
  }
  return null;
}

class DirectoryPosterGeometryStore implements PosterGeometryStore {
  DirectoryPosterGeometryStore(this.root);

  /// Геометрия одного трека после упрощения редко превышает сотни килобайт.
  static const int maxBytes = 4 * 1024 * 1024;

  final Directory root;

  File _file(String trackId) {
    final safe = trackId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File('${root.path}${Platform.pathSeparator}$safe.json');
  }

  @override
  Future<void> save(String trackId, PosterTrackGeometry geometry) async {
    await root.create(recursive: true);
    final target = _file(trackId);
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(jsonEncode(geometry.toJson()), flush: true);
    await temp.rename(target.path);
  }

  @override
  Future<PosterTrackGeometry?> load(String trackId) async {
    final file = _file(trackId);
    try {
      if (!await file.exists() || await file.length() > maxBytes) return null;
      return PosterTrackGeometry.tryFromJson(
        jsonDecode(await file.readAsString()),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> delete(String trackId) async {
    final file = _file(trackId);
    if (await file.exists()) await file.delete();
  }
}
