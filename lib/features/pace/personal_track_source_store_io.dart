/// Файловое хранилище исходных GPX неразобранных треков.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../gpx/gpx_parser.dart';
import 'personal_track_source_store.dart';

Future<PersonalTrackSourceStore> openPersonalTrackSourceStore() async {
  final support = await getApplicationSupportDirectory();
  return DirectoryPersonalTrackSourceStore(
    Directory('${support.path}${Platform.pathSeparator}personal_track_sources'),
  );
}

class DirectoryPersonalTrackSourceStore implements PersonalTrackSourceStore {
  DirectoryPersonalTrackSourceStore(this.root, {this.maxBytes = gpxMaxBytes});

  final Directory root;
  final int maxBytes;

  File _file(String trackId) {
    final safe = trackId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File('${root.path}${Platform.pathSeparator}$safe.gpx');
  }

  @override
  Future<void> write(String trackId, String content) async {
    await root.create(recursive: true);
    final target = _file(trackId);
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(content, flush: true);
    await temp.rename(target.path);
  }

  @override
  Future<String?> read(String trackId) async {
    final file = _file(trackId);
    if (!await file.exists() || await file.length() > maxBytes) return null;
    return file.readAsString();
  }

  @override
  Future<bool> exists(String trackId) => _file(trackId).exists();

  @override
  Future<void> delete(String trackId) async {
    final file = _file(trackId);
    if (await file.exists()) await file.delete();
  }
}
